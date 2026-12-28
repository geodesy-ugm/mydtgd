/* ==========================================================================
   SIPINTAS v2 — Penilaian Skripsi, Tesis, Disertasi, Kemah Kerja, Kerja Praktik & PRGG (Supabase, login tunggal MyDTGD)
   --------------------------------------------------------------------------
   * Tidak ada login di sini: sesi diambil dari portal (MyDTGD.wajibMasuk).
   * Semua data lewat Supabase dengan Row Level Security; nilai hanya
     dikirim lewat RPC sipintas.kirim_nilai (server memeriksa peran penguji).
   * Satu kode untuk semua jenis tugas akhir: perbedaan skripsi/tesis/disertasi
     ada di JENIS_CFG (label, tahap, dokumen); rubrik, bobot, peran per tahap
     (sipintas.peran_tahap) dan opsi hasil (sipintas.opsi_hasil) dari DB.
   * Disertasi: 8 komponen dinilai sendiri-sendiri (tanpa nilai akhir gabungan),
     panel bervariasi (Promotor/Ko-Promotor otomatis dari pembimbing), publikasi
     ke-1..3, BA rapat kelayakan, penguji eksternal (tamu).
   * Menu ditampilkan sesuai hak per jenis (sipintas.saya()), tetapi keamanan
     sesungguhnya ada di database.
   * Kemah Kerja, KP & PRGG: modul terpisah js/sipintas-kk.js, js/sipintas-kp.js dan js/sipintas-prgg.js
     (penilaian per kelompok), dipanggil lewat rute #/kk… dan #/prgg… dengan
     objek bantu dari file ini.
   * DOM dibangun dengan textContent (tanpa innerHTML untuk data).
   ========================================================================== */
(function () {
  "use strict";
  /** Tanggal "YYYY-MM-DD" menurut jam perangkat (WIB), bukan UTC: toISOString() mundur sehari sebelum 07.00 WIB. */
  const tglLokal = (ms = Date.now()) => { const d = new Date(ms); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`; };

  /* ------------------------------------------------------------------ util */
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));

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
    if (/penguji_ujian_id_orang_id_key/.test(m)) return "Dosen yang sama tidak boleh menjadi dua penguji pada satu ujian.";
    if (/tugas_akhir_mahasiswa_id_jenis_key/.test(m)) return `Mahasiswa ini sudah memiliki data ${J.kecil}.`;
    if (/pembimbing_tugas_akhir_id_orang_id_key/.test(m)) return "Pembimbing utama dan pendamping tidak boleh orang yang sama.";
    if (/link_(proposal|naskah|bukti)_check/.test(m)) return "Tautan harus diawali https://";
    if (/tugas_akhir_tanggal_check/.test(m)) return "Tanggal selesai tidak boleh sebelum tanggal mulai bimbingan.";
    if (/JWT|session/i.test(m)) return "Sesi Anda berakhir. Silakan masuk kembali dari portal.";
    return m;
  }

  /** Dialog konfirmasi / input. Mengembalikan false bila dibatalkan. */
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
        if (field) {
          const v = field.value.trim();
          if (input.required && !v) { field.focus(); return; }
          close(v);
        } else close(true);
      };
      dlg.oncancel = () => resolve(false);
      dlg.showModal();
      (field || btnOk).focus();
    });
  }

  /**
   * Konfirmasi meninggalkan halaman dengan perubahan yang belum disimpan (gaya SweetAlert: ikon,
   * animasi, tombol jelas) memakai <dialog> aplikasi — pengganti window.confirm bawaan browser.
   * Mengembalikan true bila pengguna memilih meninggalkan halaman.
   */
  function konfirmasiTinggalkan({ title = "Perubahan belum disimpan", ok = "Tinggalkan halaman", batal = "Tetap di halaman ini",
    body = "Skor atau isian yang Anda ubah belum disimpan dan akan hilang bila halaman ini ditinggalkan." } = {}) {
    const dlg = $("#dialog");
    if (dlg.open) dlg.close();
    return new Promise((resolve) => {
      const btnTetap = h("button", { class: "btn btn-primary", type: "button", text: batal });
      const btnPergi = h("button", { class: "btn btn-outline btn-tinggal", type: "button", text: ok });
      dlg.classList.add("dlg-alert");
      dlg.replaceChildren(
        h("div", { class: "dlg-body" },
          h("div", { class: "dlg-ikon warn", "aria-hidden": "true" }, h("span", { text: "!" })),
          h("h2", { text: title }), h("p", { text: body }),
          h("p", { class: "muted small", text: "Isian penilaian tersimpan otomatis beberapa detik setelah Anda berhenti mengetik." })),
        h("div", { class: "dlg-foot" }, btnPergi, btnTetap));
      const close = (v) => { dlg.close(); dlg.classList.remove("dlg-alert"); resolve(v); };
      btnTetap.onclick = () => close(false);
      btnPergi.onclick = () => close(true);
      dlg.oncancel = (e) => { e.preventDefault(); close(false); };
      dlg.showModal();
      btnTetap.focus();
    });
  }
  /** Penjaga perubahan formulir inti (skripsi/tesis/disertasi): { aktif: () => boolean, batal: () => void }. */
  let ubahInti = null;
  const jagaUbah = (f) => { ubahInti = f; };
  window.addEventListener("beforeunload", (e) => { if (ubahInti && ubahInti.aktif()) { e.preventDefault(); e.returnValue = ""; } });

  /** Pembulatan 2 desimal setengah-ke-atas (80,475 → 80,48), sama dengan spreadsheet; toFixed() biasa memberi 80,47. */
  const bulat2 = (v) => Number(Math.round(Number(Number(v) + "e2")) + "e-2");
  const f2 = (v) => (v === null || v === undefined || v === "" || isNaN(v)) ? "—" : bulat2(v).toFixed(2);
  const tgl = (d) => d ? window.SipintasDokumen.tglIndo(d) : "—";
  const jam = (t) => t ? String(t).slice(0, 5) : "";
  const normNim = (s) => {
    const x = String(s || "").replace(/\s/g, "").toUpperCase();
    const m = x.match(/^(\d{2})\/?(\d{6})\/?([A-Z]{2,4})\/?(\d{5})$/);
    return m ? `${m[1]}/${m[2]}/${m[3]}/${m[4]}` : null;
  };
  const inisial = (n) => String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join("").toUpperCase();

  /* ------------------------------------------------------------- konstanta */
  const STATUS_UJIAN = { dijadwalkan: "Dijadwalkan", selesai: "Selesai", dibatalkan: "Dibatalkan" };
  const HASIL = {
    proposal: [["diterima", "Diterima"], ["diterima_perbaikan", "Diterima dengan perbaikan"], ["tidak_diterima", "Tidak diterima"]],
    akhir: [["lulus", "Lulus tanpa perbaikan"], ["lulus_perbaikan", "Lulus dengan perbaikan"], ["ujian_ulang", "Ujian ulang"], ["tidak_lulus", "Tidak lulus"]],
    publikasi: [],
  };
  const STATUS_PUB = { submitted: "Submitted", diterima: "Diterima", dipublikasikan: "Dipublikasikan", dipresentasikan: "Dipresentasikan" };
  const RUANG = ["Ruang Sidang 1", "Ruang Sidang 2", "Ruang Lab CAGE", "Ruang Lab Survei Keteknikan", "Ruang Lab GGGF"];
  const NILAI_TAHAP = { proposal: "nilai_proposal", akhir: "nilai_akhir", publikasi: "nilai_publikasi" };
  const PERAN_URUT = ["ketua", "penguji1", "penguji2"];

  /** Perbedaan per jenis tugas akhir. Rubrik, bobot, dan skala huruf ada di database. */
  const JENIS_CFG = {
    skripsi: {
      id: "skripsi", nama: "Skripsi", kecil: "skripsi", tahap: ["proposal", "akhir"],
      TAHAP: { proposal: "Seminar Proposal", akhir: "Seminar Akhir" },
      PERAN: { ketua: "Ketua Sidang (Pembimbing)", penguji1: "Penguji 1", penguji2: "Penguji 2" },
      PERAN_PENDEK: { ketua: "Ketua", penguji1: "P1", penguji2: "P2" },
      slotPb: "ketua", slotNama: "Ketua Sidang",
      STATUS: { bimbingan: "Bimbingan (pra-proposal)", seminar_proposal: "Seminar Proposal", revisi_proposal: "Revisi Proposal", seminar_akhir: "Seminar Akhir",
        revisi_akhir: "Revisi Skripsi", selesai: "Selesai", batal: "Batal" },
      rumus: "(2 × Ketua + Penguji 1 + Penguji 2) / 4",
      skalaHuruf: true,         // legenda batas nilai → huruf di form penilaian (skala dari sipintas.skala_huruf jenis skripsi)
      tutupOtomatis: true,      // ujian otomatis Selesai & dikunci 24 jam setelah semua nilai (+ hasil BA) masuk — aturan di sipintas.tutup_otomatis
      drafOtomatisSaja: true,   // dosen tidak punya tombol "Simpan draf" (draf = cache otomatis; mengunci hanya saat kirim)
      pendaftaran: true,        // kotak masuk pendaftaran Google Form + jadwal massal
      templatePendaftaran: "pendaftaran_skripsi.csv",
      bobotTahap: { proposal: 1, akhir: 3 },
      jenjang: "S1", contohNim: "22/493187/TK/54013",
      judulAkhir: "Judul skripsi (seminar akhir)", naskah: "Tautan naskah skripsi",
      // Previu nilai (musyawarah huruf) di halaman penilaian tahap ini; kolom mengikuti urutPreviu
      previu: "akhir", urutPreviu: ["proposal", "akhir"], adminKontak: "helmy@ugm.ac.id",
      // Previu nilai juga di Seminar Proposal: hanya kolom proposal, nilai = NA proposal (bukan nilai akhir skripsi)
      previuTahap: { proposal: ["proposal"] },
      // Seminar akhir: nilai dikunci lewat musyawarah (pernyataan Ketua Tim Penguji) — aturan di sipintas.aturan_musyawarah
      // Log bimbingan dari Hub Mahasiswa (tab Skripsi): menu "Bimbingan" untuk dosen pembimbing & pemantau
      bimbinganHub: true,
    },
    tesis: {
      id: "tesis", nama: "Tesis", kecil: "tesis", tahap: ["proposal", "akhir", "publikasi"],
      TAHAP: { proposal: "Seminar Proposal", akhir: "Seminar Tesis", publikasi: "Naskah Publikasi" },
      PERAN: { ketua: "Ketua Tim Penguji", penguji1: "Anggota", penguji2: "Pembimbing (Anggota)" },
      PERAN_PENDEK: { ketua: "Ketua", penguji1: "Anggota", penguji2: "Pemb." },
      slotPb: "penguji2", slotNama: "Penguji 2 (bobot 0,50)",
      STATUS: { bimbingan: "Bimbingan (pra-proposal)", seminar_proposal: "Seminar Proposal", revisi_proposal: "Revisi Proposal", seminar_akhir: "Seminar Tesis",
        revisi_akhir: "Revisi Tesis", selesai: "Selesai", batal: "Batal" },
      rumus: "0,25 × Ketua + 0,25 × Anggota + 0,50 × Pembimbing",
      skalaHuruf: true,         // legenda batas nilai → huruf di form penilaian (skala tesis dari sipintas.skala_huruf: A ≥ 85 …)
      tutupOtomatis: true,      // seminar proposal, seminar tesis & naskah publikasi otomatis Selesai & dikunci 24 jam setelah ketiga nilai (+ hasil BA, kecuali publikasi) masuk
      drafOtomatisSaja: true,   // dosen tidak punya tombol "Simpan draf" (draf = cache otomatis; mengunci hanya saat kirim)
      pendaftaran: true,        // kotak masuk pendaftaran Google Form
      formTunggal: true,        // SATU form untuk proposal & seminar tesis: kolom "Daftar Seminar" menentukan tahap
      jadwalPerMahasiswa: true, // seminar tesis tidak per sesi: tanggal/jam/ruang per mahasiswa
      templatePendaftaran: "pendaftaran_tesis.csv",
      bobotTahap: { proposal: 2, akhir: 5, publikasi: 1 },
      jenjang: "S2", contohNim: "24/541053/PTK/15930",
      judulAkhir: "Judul tesis (seminar tesis)", naskah: "Tautan naskah tesis",
      previu: "akhir", urutPreviu: ["proposal", "publikasi", "akhir"], adminKontak: "afiat@ugm.ac.id",
      // Previu satu tahap (3 Des): Previu Nilai Proposal Tesis & Previu Nilai Naskah Publikasi Tesis
      previuTahap: { proposal: ["proposal"], publikasi: ["publikasi"] },
      // Magister by Research (18 Des): tugas_akhir.program = "mbr"; jalur publikasi MBR = 1 jurnal internasional bereputasi
      // (1 naskah, seperti Reguler) ATAU 2 prosiding konferensi internasional bereputasi (jumlah_naskah = 2 -> Naskah Publikasi 1 & 2,
      // rubrik sama; NA = (2 x Proposal + 5 x Seminar Tesis + 1 x rata-rata naskah 1 & 2) / 8).
      programMBR: true,
      previuPeran: { ketua: "Ketua", penguji1: "Anggota", penguji2: "Pembimbing" },
    },
    disertasi: {
      id: "disertasi", nama: "Disertasi", kecil: "disertasi",
      tahap: ["komprehensif", "seminar1", "seminar2", "kelayakan", "publikasi", "tertutup", "naskah_akhir", "kinerja"],
      TAHAP: { komprehensif: "Ujian Komprehensif", seminar1: "Seminar Hasil 1", seminar2: "Seminar Hasil 2", kelayakan: "Kelayakan Naskah",
        publikasi: "Publikasi", tertutup: "Ujian Tertutup", naskah_akhir: "Naskah Akhir", kinerja: "Kinerja" },
      PERAN: { ketua: "Ketua", penguji1: "Anggota Tim Penilai 1", penguji2: "Anggota Tim Penilai 2", promotor: "Promotor",
        kopromotor1: "Ko-Promotor 1", kopromotor2: "Ko-Promotor 2", pembahas1: "Pembahas 1", pembahas2: "Pembahas 2",
        eksternal1: "Penguji Eksternal 1", eksternal2: "Penguji Eksternal 2" },
      PERAN_PENDEK: { ketua: "Ketua", penguji1: "A1", penguji2: "A2", promotor: "Prom.", kopromotor1: "Ko-1", kopromotor2: "Ko-2",
        pembahas1: "Pmb-1", pembahas2: "Pmb-2", eksternal1: "Eks-1", eksternal2: "Eks-2" },
      slotPb: "promotor", slotNama: "Promotor",
      STATUS: { bimbingan: "Bimbingan (pra-komprehensif)", komprehensif: "Ujian Komprehensif", seminar1: "Seminar 1", seminar2: "Seminar 2", kelayakan: "Ujian Kelayakan",
        tertutup: "Ujian Tertutup", naskah_akhir: "Naskah Akhir", kinerja: "Kinerja", selesai: "Selesai", batal: "Batal" },
      rumus: "rata-rata semua penilai",
      bobotTahap: {},
      jenjang: "S3", contohNim: "23/530877/STK/01182",
      judulAkhir: "Judul disertasi", naskah: "Tautan naskah disertasi",
      jumlahPb: 3, labelPb: ["Promotor", "Ko-Promotor 1", "Ko-Promotor 2"],
      // tahap yang punya berita acara & template; publikasi/naskah akhir/kinerja hanya rekap nilai
      ba: ["komprehensif", "seminar1", "seminar2", "kelayakan", "tertutup"],
      // isian tambahan per penilai (form lama): k = komentar, s = saran, a = alasan penolakan, r = rekomendasi hasil
      catatanPenilai: { komprehensif: "ksr", seminar1: "ks", seminar2: "ks", tertutup: "ksar" },
      formNilai: { komprehensif: "1_Form Penilaian Ujian Komprehensif.docx", seminar1: "2_Form Penilaian Seminar 1.docx",
        seminar2: "3_Form Penilaian Seminar 2.docx", kelayakan: "4_Form Penilaian Kelayakan Naskah Disertasi.docx",
        publikasi: "5_Form Penilaian Publikasi.docx", tertutup: "6_Form Penilaian Ujian Tertutup.docx",
        naskah_akhir: "7_Form Penilaian Naskah Akhir.docx", kinerja: "8_Form Penilaian Kinerja.docx" },
      formBA: { komprehensif: "1_Form BA Ujian Komprehensif.docx", seminar1: "2_Form BA Seminar 1.docx", seminar2: "3_Form BA Seminar 2.docx",
        tertutup: "6_Form BA Ujian Tertutup.docx", pendahuluan: "4_Form BA Rapat Pendahuluan Kelayakan Naskah dan Publikasi.docx",
        pleno: "5_Form BA Rapat Pleno Kelayakan Naskah dan Publikasi.docx" },
    },
  };
  JENIS_CFG.skripsi.jumlahPb = 2; JENIS_CFG.tesis.jumlahPb = 2;
  JENIS_CFG.skripsi.labelPb = JENIS_CFG.tesis.labelPb = ["Pembimbing utama", "Pembimbing pendamping"];
  const JENIS_V2 = Object.keys(JENIS_CFG);
  // Modul non-tugas-akhir yang sudah v2 (punya file modul sendiri, mis. sipintas-kk.js)
  const MODUL_LAIN = { kk: { nama: "Kemah Kerja", kecil: "Kemah Kerja", tahap: [], PERAN: {}, TAHAP: {}, STATUS: {} },
    kp: { nama: "Kerja Praktik", kecil: "KP", tahap: [], PERAN: {}, TAHAP: {}, STATUS: {} },
    prgg: { nama: "PRGG", kecil: "PRGG", tahap: [], PERAN: {}, TAHAP: {}, STATUS: {} } };
  const MODUL_V2 = [...JENIS_V2, ...Object.keys(MODUL_LAIN)];
  // Modul yang menampilkan "Rekap Nilai" juga untuk dosen biasa (hanya mahasiswa yang ia bimbing/uji)
  const REKAP_DOSEN = ["skripsi", "tesis", "prgg"];   // prgg: kelompok yang ia bimbing/uji (26 Des 2026)
  const cfgOf = (j) => JENIS_CFG[j] || MODUL_LAIN[j];
  let KK = null;   // modul Kemah Kerja (window.SipintasKK)
  let PRGG = null; // modul PRGG (window.SipintasPRGG)
  let KP = null;   // modul Kerja Praktik (window.SipintasKP)
  let EKS = null;  // Dashboard Eksekutif di Beranda (window.SipintasEksekutif) — hanya pejabat (sipintas.saya().eksekutif)
  /** Modul penilaian per kelompok yang aktif (rute #/kk, #/kp, #/prgg). */
  const modulKelompok = () => ({ kk: KK, kp: KP, prgg: PRGG });

  // Semua modul SIPINTAS (semuanya sudah v2 di Supabase; kode v1 dihapus 18 Des 2026)
  const MODUL = [
    { id: "skripsi", foto: "assets/kartu-skripsi.jpeg", nama: "Skripsi", ikon: "S1", accent: "#1b5fd1", v2: true, desc: "Seminar proposal dan seminar akhir skripsi Sarjana Teknik Geodesi." },
    { id: "tesis", foto: "assets/kartu-tesis.jpeg", nama: "Tesis", ikon: "S2", accent: "#805ad5", v2: true, desc: "Seminar proposal, seminar tesis, dan naskah publikasi Magister Teknik Geomatika." },
    { id: "disertasi", foto: "assets/kartu-disertasi.jpg", nama: "Disertasi", ikon: "S3", accent: "#2c7a7b", v2: true,
      desc: "Ujian komprehensif, seminar hasil, kelayakan naskah & publikasi, ujian tertutup, naskah akhir, dan kinerja Doktor." },
    { id: "kk", foto: "assets/kartu-kk.jpg", nama: "Kemah Kerja", ikon: "KK", accent: "#2f855a", v2: true, desc: "Tes Awal, Ujian Praktik, shift 1–3 lapangan, dan studio Kemah Kerja — dinilai per kelompok." },
    { id: "kp", foto: "assets/kartu-kp.jpeg", nama: "Kerja Praktik", ikon: "KP", accent: "#dd6b20", v2: true,
      desc: "Kerja Praktik di instansi: dosen pembimbing (60%) dan pembimbing instansi lewat Google Form (40%) — per kelompok." },
    { id: "prgg", foto: "assets/kartu-prgg.jpeg", nama: "PRGG", full: "Proyek Rekayasa Geodesi Geoinformatika", ikon: "PR", accent: "#c53030", v2: true,
      desc: "Proyek Rekayasa Geodesi-Geoinformatika (capstone design): pembimbing & dua penguji menilai 11 CPMK — per kelompok." },
  ];

  /* ------------------------------------------------------------- jenis aktif */
  let JENIS = "skripsi", J = JENIS_CFG.skripsi;
  let PERAN = J.PERAN, TAHAP = J.TAHAP, STATUS_TA = J.STATUS;
  const R = (p = "") => "#/" + JENIS + p;     // tautan di dalam modul aktif

  /* ------------------------------------------------------------------ data */
  let DB, me = null, lvl = null, isAdmin = false, isPantau = false, isDosen = false;
  let realAdmin = false, realPantau = false, modeDosen = false;
  let tamuSaja = false, jenisTamu = new Set();   // penguji eksternal: hanya modul yang ia uji
  const lvlOf = (j) => (me && me.akses && me.akses[j]) || null;
  const adminOf = (j) => ["admin", "superadmin"].includes(lvlOf(j));
  const pantauOf = (j) => adminOf(j) || lvlOf(j) === "pemantau";
  const adminTampil = (j) => !modeDosen && adminOf(j);
  const pantauTampil = (j) => !modeDosen && pantauOf(j);

  function setJenis(j) {
    JENIS = j; J = cfgOf(j);
    PERAN = J.PERAN; TAHAP = J.TAHAP; STATUS_TA = J.STATUS;
    lvl = lvlOf(j);
    realAdmin = adminOf(j);
    realPantau = pantauOf(j);
    terapkanMode();
  }

  const SP = () => DB.schema("sipintas");
  const CORE = () => DB.schema("core");
  async function q(p) {
    const { data, error } = await p;
    if (error) throw error;
    return data;
  }
  const cache = {};
  async function dosenList() {
    if (!cache.dosen) cache.dosen = await q(SP().from("v_dosen").select("orang_id,kode_dosen,nama,nama_gelar,email,status").order("nama"));
    return cache.dosen;
  }
  async function rubrik(tahap) {
    const k = "rubrik_" + JENIS + "_" + tahap;
    if (!cache[k]) {
      const [r, b] = await Promise.all([
        q(SP().from("rubrik").select("id,no,kelompok,uraian,cpmk,pi,saran,keterangan").eq("jenis", JENIS).eq("tahap", tahap).eq("aktif", true).order("no")),
        q(SP().from("bobot_kelompok").select("kelompok,nama,bobot").eq("jenis", JENIS).eq("tahap", tahap)),
      ]);
      cache[k] = { butir: r, bobot: Object.fromEntries(b.map((x) => [x.kelompok, x])) };
    }
    return cache[k];
  }
  /** Referensi publikasi (jenis & skor tempat publikasi). */
  /** Per jenis tugas akhir: skor tempat publikasi tesis ≠ disertasi (migrasi 09). */
  async function refPublikasi(jenisTa = "tesis") {
    cache.pub = cache.pub || {};
    if (!cache.pub[jenisTa]) {
      const [jp, sk] = await Promise.all([
        q(SP().from("jenis_publikasi").select("kode,label,urutan").order("urutan")),
        q(SP().from("skor_tempat_publikasi").select("jenis_publikasi,status_publikasi,skor,isi_otomatis").eq("jenis_ta", jenisTa)),
      ]);
      const dipakai = new Set(sk.map((s) => s.jenis_publikasi));
      cache.pub[jenisTa] = { jenis: jp.filter((j) => dipakai.has(j.kode)),
        skor: Object.fromEntries(sk.map((s) => [s.jenis_publikasi + "|" + s.status_publikasi, Number(s.skor)])),
        // nilai yang diisikan otomatis ke butir lain (tesis: jurnal internasional / Sinta 1-2 diterima = 85, boleh diubah penguji)
        otomatis: Object.fromEntries(sk.filter((s) => s.isi_otomatis != null).map((s) => [s.jenis_publikasi + "|" + s.status_publikasi, Number(s.isi_otomatis)])) };
    }
    return cache.pub[jenisTa];
  }
  /** Teks rumus nilai per penilai dari bobot kelompok di database. */
  function teksRumus(rb) {
    const ks = Object.keys(rb.bobot).sort();
    if (ks.length <= 1) return `Nilai = rata-rata ${rb.butir.length} butir.`;
    const tot = ks.reduce((a, k) => a + Number(rb.bobot[k].bobot), 0);
    return `Nilai = (${ks.map((k) => `${Number(rb.bobot[k].bobot)}${k}`).join(" + ")}) / ${tot}.`;
  }

  /* ------------------------------------------------ referensi peran & hasil */
  // Dimuat sekali saat boot: PT[jenis][tahap] = [{peran,label,urutan,wajib,dari_pembimbing,penulis_ba}], OPSI[jenis][tahap] = [[kode,label]]
  const PT = {}, OPSI = {};
  async function muatReferensi() {
    const [pt, oh] = await Promise.all([
      q(SP().from("peran_tahap").select("jenis,tahap,peran,label,urutan,wajib,dari_pembimbing,penulis_ba").order("urutan")),
      q(SP().from("opsi_hasil").select("jenis,tahap,kode,label,urutan").order("urutan")),
    ]);
    pt.forEach((r) => { ((PT[r.jenis] = PT[r.jenis] || {})[r.tahap] = PT[r.jenis][r.tahap] || []).push(r); });
    oh.forEach((r) => { ((OPSI[r.jenis] = OPSI[r.jenis] || {})[r.tahap] = OPSI[r.jenis][r.tahap] || []).push([r.kode, r.label]); });
  }
  /** Daftar peran tahap ini (urut). Cadangan: ketua/penguji1/penguji2. */
  const peranTahap = (tahap) => ((PT[JENIS] || {})[tahap]) || PERAN_URUT.map((p, i) => ({ peran: p, label: PERAN[p], urutan: i + 1, wajib: true,
    dari_pembimbing: p === J.slotPb ? 1 : null, penulis_ba: p === "ketua" }));
  const labelPeran = (tahap, peran) => (peranTahap(tahap).find((x) => x.peran === peran) || {}).label || PERAN[peran] || peran;
  const hasilList = (tahap) => ((OPSI[JENIS] || {})[tahap]) || HASIL[tahap] || [];
  const labelHasil = (tahap, kode) => kode ? ((hasilList(tahap).find(([v]) => v === kode) || [, kode])[1]) : "";
  const labelTahap = (r) => (TAHAP[r.tahap] || r.label_tahap || r.tahap) + (JENIS === "disertasi" && r.tahap === "publikasi" ? ` ke-${r.ke || 1}`
    : J.programMBR && r.tahap === "publikasi" && (duaNaskah(r) || (r.ke || 1) > 1) ? ` ${r.ke || 1}` : "");
  /** Label komponen pada rumus nilai akhir: tesis MBR memakai rata-rata Naskah Publikasi 1 & 2. */
  const labelBobot = (tp, mbr) => (tp === "publikasi" && mbr ? `rata-rata ${TAHAP.publikasi} 1 & 2` : TAHAP[tp]);
  const LABEL_PROGRAM = { reguler: "Reguler", mbr: "Magister by Research (MBR)" };
  const LABEL_JALUR_MBR = { 1: "1 jurnal internasional bereputasi", 2: "2 prosiding konferensi internasional bereputasi" };
  /** Tesis dengan dua naskah publikasi (MBR jalur prosiding). MBR jalur jurnal & Reguler: satu naskah. */
  function duaNaskah(r) { return !!J.programMBR && !!r && Number(r.jumlah_naskah) === 2; }
  const lencanaMBR = (r) => (J.programMBR && r && r.program === "mbr"
    ? h("span", { class: "badge info", title: `${LABEL_PROGRAM.mbr}: ${LABEL_JALUR_MBR[duaNaskah(r) ? 2 : 1]}`,
        text: duaNaskah(r) ? "MBR · 2 prosiding" : "MBR · jurnal" }) : null);
  const adaBA = (tahap) => !J.ba || J.ba.includes(tahap);

  /** Penguji/promotor eksternal (tamu) — hanya terbaca admin SIPINTAS (RLS core.tamu). */
  async function tamuList(segarkan = false) {
    if (segarkan || !cache.tamu) {
      try { cache.tamu = await q(SP().from("v_tamu").select("orang_id,nama,nama_gelar,email,instansi,berlaku_sampai,aktif").order("nama")); }
      catch (_) { cache.tamu = []; }
    }
    return cache.tamu;
  }

  /** Dialog tambah penguji/promotor eksternal → RPC tambah_tamu. Mengembalikan orang_id atau null. */
  async function dialogTamu() {
    const dlg = $("#dialog");
    return new Promise((resolve) => {
      const fEmail = h("input", { class: "input", type: "email", placeholder: "nama@instansi.ac.id", "aria-label": "Email" });
      const fNama = h("input", { class: "input", placeholder: "Nama tanpa gelar", "aria-label": "Nama" });
      const fGelar = h("input", { class: "input", placeholder: "mis. Prof. Dr. Nama Lengkap, M.Sc.", "aria-label": "Nama bergelar" });
      const fInst = h("input", { class: "input", placeholder: "Instansi / universitas", "aria-label": "Instansi" });
      const fSampai = h("input", { class: "input", type: "date", "aria-label": "Berlaku sampai" });
      const btnOk = h("button", { class: "btn btn-primary", type: "button", text: "Simpan" });
      const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
      dlg.replaceChildren(
        h("div", { class: "dlg-body" }, h("h2", { text: "Penguji / promotor eksternal" }),
          h("p", { class: "muted small", text: "Orang di luar Departemen Teknik Geodesi. Ia masuk ke MyDTGD dengan email ini (akun Google) dan hanya dapat membuka ujian yang ia uji. Akses berakhir otomatis (diperpanjang sampai 30 hari setelah tanggal ujian yang ditugaskan)." }),
          h("div", { class: "form-grid" },
            h("div", { class: "field span-all" }, h("label", { text: "Email *" }), fEmail),
            h("div", { class: "field" }, h("label", { text: "Nama *" }), fNama),
            h("div", { class: "field" }, h("label", { text: "Nama bergelar" }), fGelar),
            h("div", { class: "field" }, h("label", { text: "Instansi" }), fInst),
            h("div", { class: "field" }, h("label", { text: "Berlaku sampai" }), fSampai,
              h("span", { class: "hint", text: "Kosongkan = 90 hari dari sekarang." })))),
        h("div", { class: "dlg-foot" }, btnNo, btnOk));
      const close = (v) => { dlg.close(); resolve(v); };
      btnNo.onclick = () => close(null);
      dlg.oncancel = () => resolve(null);
      btnOk.onclick = async () => {
        if (!fEmail.value.trim() || !fNama.value.trim()) { toast("Email dan nama wajib diisi.", "bad"); return; }
        btnOk.disabled = true;
        try {
          const id = await q(SP().rpc("tambah_tamu", { p_email: fEmail.value.trim(), p_nama: fNama.value.trim(), p_nama_gelar: fGelar.value.trim() || null,
            p_instansi: fInst.value.trim() || null, p_berlaku_sampai: fSampai.value || null }));
          await tamuList(true);
          toast("Penguji eksternal tersimpan.", "ok");
          close(id);
        } catch (e) { toast(pesanError(e), "bad"); btnOk.disabled = false; }
      };
      dlg.showModal(); fEmail.focus();
    });
  }

  /* ---------------------------------------------------------------- render */
  const app = () => $("#app");
  // Rute yang sedang dirender. Bila pengguna sudah pindah halaman saat data masih dimuat,
  // hasil halaman lama dibuang (tidak menimpa halaman baru).
  let ruteAktif = null;
  const basi = () => ruteAktif !== null && location.hash !== ruteAktif;
  function tampil(...nodes) {
    if (basi()) return;
    app().replaceChildren(...nodes.flat(Infinity).filter((n) => n !== null && n !== undefined && n !== false));
    document.body.classList.remove("is-loading");
    app().focus({ preventScroll: true });
    window.scrollTo({ top: 0 });
  }
  function memuat(teks = "Memuat data…") {
    if (basi()) return;
    app().replaceChildren(h("div", { class: "loading-screen" }, h("span", { class: "spinner", "aria-hidden": "true" }), h("p", { text: teks })));
  }
  function halamanError(judul, isi, aksi) {
    tampil(h("div", { class: "empty" }, h("h2", { text: judul }), h("p", { class: "muted", style: { margin: "8px 0 16px" }, text: isi }), aksi || null));
  }
  function kepala(eyebrow, judul, sub, kanan) {
    return h("div", { class: "page-head" },
      h("div", null, eyebrow ? h("p", { class: "eyebrow", text: eyebrow }) : null, h("h1", { text: judul }),
        sub ? h("p", { class: "muted", style: { marginTop: "6px" }, text: sub }) : null),
      kanan || null);
  }
  /** Hero Beranda bergaya seragam dengan AKURASI & Dokumen Geodesi: banner foto gedung + gradasi biru tua. */
  function hero(eyebrow, judul, sub) {
    const el = h("section", { class: "hero" }, h("p", { class: "eyebrow", text: eyebrow }), h("h1", { text: judul }), sub ? h("p", { text: sub }) : null);
    el.style.setProperty("--hero-foto", `url("${new URL("assets/geodesi.jpg", document.baseURI).href}")`);   // variabel CSS butuh setProperty
    return el;
  }
  const kembali = (href, teks) => h("a", { class: "back", href }, "← " + teks);
  function badgeStatusTA(s) {
    const cls = { selesai: "ok", seminar_proposal: "", seminar_akhir: "", revisi_proposal: "warn", revisi_akhir: "warn", batal: "dim" }[s] ?? (STATUS_TA[s] ? "" : "dim");
    return h("span", { class: "badge " + cls, text: STATUS_TA[s] || s });
  }
  function progres(n, total = 3) {
    return h("span", { class: "progress", title: `${n} dari ${total} penguji sudah mengirim nilai final` },
      Array.from({ length: total }, (_, i) => h("i", { class: i < n ? "on" : "" })), ` ${n}/${total}`);
  }

  /* ---------------------------------------------------------------- navbar */
  function renderNav(modul, seksi) {
    const nav = [h("a", { href: "#/", class: modul === "" ? "active" : "", "aria-current": modul === "" ? "page" : null, text: "Beranda" })];
    MODUL.forEach((m) => {
      if (tamuSaja && !(m.v2 && jenisTamu.has(m.id))) return;
      if (m.v2) {
        if (!(isDosen || pantauOf(m.id))) return;
        nav.push(h("a", { href: `#/${m.id}`, class: modul === m.id ? "active" : "", "aria-current": modul === m.id ? "page" : null, text: m.nama }));
      }
    });
    $("#mainNav").replaceChildren(...nav);

    const bar = $("#subBar");
    if (MODUL_V2.includes(modul)) {
      const items = [];
      if (isDosen) items.push([R(), "Penilaian Saya", seksi === "penilaian"]);
      if (modul === "kk" && KK && KK.bolehPeta()) items.push([R("/peta"), "Peta Lokasi", seksi === "peta"], [R("/monitoring"), "Monitoring Progress", seksi === "monitoring"]);   // seluruh dosen (27–28 Des 2026)
      if (isDosen && modul === "prgg") items.push([R("/tema"), "Tema PRGG", seksi === "tema"]);   // tema untuk Pendaftaran PRGG (Hub Mahasiswa)
      if (J.bimbinganHub && (isDosen || bolehPantauBimbingan())) items.push([R("/bimbingan"), "Bimbingan", seksi === "bimbingan"]);   // log bimbingan (Hub Mahasiswa)
      if (isPantau || (isDosen && REKAP_DOSEN.includes(modul))) items.push([R("/rekap"), "Rekap Nilai", seksi === "rekap"]);
      if (isAdmin) items.push([R("/admin"), "Admin " + J.nama, seksi === "admin"]);
      $("#subTitle").textContent = J.nama;
      $("#subNav").replaceChildren(...items.map(([href, label, active]) =>
        h("a", { href, class: active ? "active" : "", "aria-current": active ? "page" : null, text: label })));
      bar.hidden = items.length === 0;
    } else bar.hidden = true;
    $("#modeBanner").hidden = !modeDosen;
  }

  /** Pratinjau "dosen biasa" untuk admin/pemantau/superadmin: hanya mengubah tampilan, bukan hak di database. */
  function terapkanMode() {
    isAdmin = !modeDosen && realAdmin;
    isPantau = !modeDosen && realPantau;
    const b = $("#btnModeDosen");
    const adaPeranLain = me && MODUL_V2.some((j) => pantauOf(j));
    b.hidden = !(adaPeranLain && isDosen);
    b.textContent = modeDosen ? "Kembali ke tampilan admin" : "Lihat sebagai dosen biasa";
  }
  function gantiMode(dosen) {
    modeDosen = dosen;
    try { dosen ? sessionStorage.setItem("sipintas.tampilan", "dosen") : sessionStorage.removeItem("sipintas.tampilan"); } catch (_) { /* abaikan */ }
    terapkanMode();
    $("#userDropdown").hidden = true;
    toast(dosen ? "Mode pratinjau dosen biasa aktif." : "Kembali ke tampilan admin.");
    if (dosen && /admin|rekap/.test(location.hash)) location.hash = R();
    else route();
  }

  /* ------------------------------------------------------------- paginasi */
  function potong(rows, st) { return rows.slice((st.page - 1) * st.size, st.page * st.size); }
  function pager(total, st, onChange, sizes = [10, 20, 50, 100]) {
    const pages = Math.max(1, Math.ceil(total / st.size));
    if (st.page > pages) st.page = pages;
    const a = total ? (st.page - 1) * st.size + 1 : 0, b = Math.min(total, st.page * st.size);
    const go = (p) => { st.page = p; onChange(); };
    const btn = (label, p, opts = {}) => h("button", { type: "button", class: opts.active ? "active" : "", disabled: !!opts.disabled,
      "aria-label": opts.aria || `Halaman ${p}`, "aria-current": opts.active ? "page" : null, text: label, on: { click: () => go(p) } });
    const nums = [];
    for (let i = 1; i <= pages; i++) {
      if (pages <= 7 || i === 1 || i === pages || Math.abs(i - st.page) <= 1) nums.push(btn(String(i), i, { active: i === st.page }));
      else if (Math.abs(i - st.page) === 2) nums.push(h("span", { class: "gap", text: "…" }));
    }
    const size = h("select", { "aria-label": "Baris per halaman", on: { change: (e) => { st.size = Number(e.target.value); st.page = 1; onChange(); } } },
      sizes.map((s) => h("option", { value: s, text: `${s} / halaman`, selected: s === st.size })));
    return h("div", { class: "pager" },
      h("span", { text: `Menampilkan ${a}–${b} dari ${total}` }),
      h("div", { class: "pages" }, btn("‹ Sebelumnya", st.page - 1, { disabled: st.page <= 1, aria: "Halaman sebelumnya" }), nums,
        btn("Berikutnya ›", st.page + 1, { disabled: st.page >= pages, aria: "Halaman berikutnya" }), size));
  }
  const tglKey = (d) => d || "";
  function urutTanggal(rows, key, desc = true) {
    return rows.slice().sort((x, y) => {
      const a = tglKey(x[key]), b = tglKey(y[key]);
      if (!a && !b) return 0; if (!a) return 1; if (!b) return -1;   // tanpa tanggal selalu di bawah
      return desc ? b.localeCompare(a) : a.localeCompare(b);
    });
  }
  /** State per jenis (filter & halaman tetap tersimpan saat berpindah modul). */
  const stateJenis = {};
  function st(nama, awal) {
    const k = JENIS + ":" + nama;
    if (!stateJenis[k]) stateJenis[k] = typeof awal === "function" ? awal() : { ...awal };
    return stateJenis[k];
  }

  function renderUser(user) {
    const meta = user.user_metadata || {};
    const nama = me.nama || meta.full_name || user.email;
    $("#userName").textContent = nama.split(" ")[0];
    $("#userFull").textContent = me.nama_gelar || nama;
    $("#userEmail").textContent = me.email;
    const av = $("#userAvatar");
    if (meta.avatar_url || meta.picture) {
      const url = meta.avatar_url || meta.picture;
      if (/^https:\/\//.test(url)) av.style.backgroundImage = `url("${url.replace(/"/g, "")}")`;
    } else av.textContent = inisial(nama);
    const chips = [];
    if (me.superadmin) chips.push(["Superadmin", "gold"]);
    else MODUL_V2.forEach((j) => {
      if (lvlOf(j) === "admin") chips.push(["Admin " + cfgOf(j).kecil, "gold"]);
      else if (lvlOf(j) === "pemantau") chips.push(["Pemantau " + cfgOf(j).kecil, ""]);
    });
    if (isDosen) chips.push(["Dosen", "dim"]);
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

  /* ================================================================ BERANDA SIPINTAS (semua modul) */
  /** Foto latar kartu modul (sipintas/assets/kartu-<modul>.jpg) — dipasang hanya bila berkasnya ada. */
  const fotoAda = {};
  function pasangFoto(el, src) {
    if (!src) return;
    const abs = new URL(src, document.baseURI).href;      // url() di variabel CSS diselesaikan relatif ke file CSS, jadi pakai URL absolut
    const pasang = () => { el.classList.add("has-foto"); el.style.setProperty("--foto", `url("${abs}")`); };
    if (fotoAda[src] === true) return pasang();
    if (fotoAda[src] === false) return;
    const img = new Image();
    img.onload = () => { fotoAda[src] = true; pasang(); };
    img.onerror = () => { fotoAda[src] = false; };
    img.src = abs;
  }
  async function viewHub(tab = "modul") {
    const eks = !!(me.eksekutif && EKS);
    if (tab === "eksekutif" && !eks) { location.replace("#/"); return; }
    const jamNow0 = new Date().getHours();
    const sapa0 = jamNow0 < 11 ? "Selamat pagi" : jamNow0 < 15 ? "Selamat siang" : jamNow0 < 18 ? "Selamat sore" : "Selamat malam";
    // Tab Beranda khusus pejabat: Modul penilaian | Dashboard Eksekutif (#/ dan #/eksekutif)
    const tabBeranda = eks ? h("div", { class: "seg-tabs", role: "tablist", "aria-label": "Tampilan beranda" },
      h("a", { href: "#/", role: "tab", class: tab === "modul" ? "active" : "", "aria-selected": String(tab === "modul"), text: "Modul penilaian" }),
      h("a", { href: "#/eksekutif", role: "tab", class: tab === "eksekutif" ? "active" : "", "aria-selected": String(tab === "eksekutif"), text: "Dashboard Eksekutif" })) : null;
    if (tab === "eksekutif") {
      const wadah = h("div", { class: "eks-root" });
      tampil(hero("Penilaian Terintegrasi", `${sapa0}, ${me.nama.split(" ")[0]}`,
        `Dashboard Eksekutif${me.jabatan ? " · " + me.jabatan : ""} — progres tugas akhir dan beban dosen, Departemen Teknik Geodesi FT UGM.`),
        tabBeranda, wadah);
      return EKS.render(wadah);
    }
    memuat();
    const staf = me.superadmin || (me.jenis || []).some((j) => ["dosen", "tendik", "tamu", "thl"].includes(j))
      || Object.values(me.akses || {}).some((l) => l === "admin" || l === "pemantau");
    if (!staf) {
      return halamanError("SIPINTAS untuk dosen & pengelola penilaian", "Akun Anda tidak memiliki peran penilaian di SIPINTAS.",
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    const menunggu = Object.fromEntries(MODUL_V2.map((j) => [j, 0]));
    if (isDosen) {
      const rows = await q(SP().from("v_kartu_ujian").select("jenis,ujian_id,status_ujian,dikunci,penilaian_saya_final,penilaian_saya_terkirim").not("peran_saya", "is", null));
      rows.filter((r) => r.status_ujian === "dijadwalkan" && !r.dikunci && r.penilaian_saya_final !== true && r.penilaian_saya_terkirim !== true)
        .forEach((r) => { menunggu[r.jenis] = (menunggu[r.jenis] || 0) + 1; });
      if (!tamuSaja) {
        for (const [id, mod] of Object.entries(modulKelompok())) {
          if (mod) { try { menunggu[id] = await mod.jumlahMenunggu(); } catch (_) { /* abaikan */ } }
        }
      }
    }
    const jamNow = new Date().getHours();
    const sapa = jamNow < 11 ? "Selamat pagi" : jamNow < 15 ? "Selamat siang" : jamNow < 18 ? "Selamat sore" : "Selamat malam";

    const modulTampil = tamuSaja ? MODUL.filter((m) => m.v2 && jenisTamu.has(m.id)) : MODUL;
    const jenisTampil = tamuSaja ? JENIS_V2.filter((j) => jenisTamu.has(j)) : MODUL_V2;
    const kartuModul = modulTampil.map((m) => {
      if (m.v2) {
        const akses = isDosen || pantauOf(m.id);
        const links = [];
        if (isDosen) links.push([`#/${m.id}`, "Penilaian Saya"]);
        if (pantauTampil(m.id) || (isDosen && REKAP_DOSEN.includes(m.id))) links.push([`#/${m.id}/rekap`, "Rekap Nilai"]);
        if (adminTampil(m.id)) links.push([`#/${m.id}/admin`, "Admin " + m.nama]);
        const utama = akses && links.length ? links[0][0] : null;   // klik kartu → Penilaian Saya (atau menu pertama)
        const kartu = h("article", { class: "card module" + (akses ? "" : " is-off") + (utama ? " is-link" : ""), style: { "--accent": m.accent } },
          h("div", { class: "module-head" }, h("span", { class: "module-icon", text: m.ikon }),
            h("div", null, h("h3", null, utama ? h("a", { class: "module-link", href: utama, text: m.nama }) : m.nama),
              h("span", { class: "badge ok", text: "Versi baru" }))),
          h("p", { text: m.desc }),
          isDosen && menunggu[m.id] ? h("p", null, h("span", { class: "badge bad", text: `${menunggu[m.id]} menunggu penilaian Anda` })) : null,
          akses ? h("div", { class: "links" }, links.map(([href, t]) => h("a", { href, text: t })))
            : h("p", { class: "small", text: "Anda belum memiliki peran di modul ini." }));
        pasangFoto(kartu, m.foto);
        return kartu;
      }
      return null;   // semua modul sudah v2; modul lama (lama.html) dihapus 18 Des 2026
    });

    tampil(
      hero("Penilaian Terintegrasi", `${sapa}, ${me.nama.split(" ")[0]}`, "Sistem Penilaian Terintegrasi Sistematis — penilaian skripsi, tesis, disertasi, Kemah Kerja, Kerja Praktik, dan PRGG Departemen Teknik Geodesi FT UGM."),
      tabBeranda,
      tamuSaja ? h("div", { class: "notice info", text: `Anda masuk sebagai penguji eksternal${me.instansi ? " (" + me.instansi + ")" : ""}. Hanya ujian yang ditugaskan kepada Anda yang ditampilkan.` }) : null,
      isDosen ? h("div", { class: "stats" }, jenisTampil.map((j) =>
        h("a", { class: "stat" + (menunggu[j] ? " warn" : ""), href: `#/${j}`, style: { textDecoration: "none" } },
          h("b", { text: menunggu[j] }), h("span", { text: `Penilaian ${cfgOf(j).kecil} menunggu` })))) : null,
      h("h2", { class: "section-title", text: "Modul penilaian" }),
      h("div", { class: "modules" }, kartuModul),
      tamuSaja || MODUL.every((m) => m.v2) ? null : h("p", { class: "muted small", style: { marginTop: "16px" },
        text: "Modul bertanda “versi lama” masih memakai sistem sebelumnya dan akan diperbarui satu per satu ke SIPINTAS v2." }));
  }

  /* ================================================================ PENILAIAN SAYA */
  async function viewBeranda() {
    if (!isDosen) {
      if (isAdmin) return (location.hash = R("/admin"));
      if (isPantau) return (location.hash = R("/rekap"));
      return halamanError(`Belum ada akses SIPINTAS ${J.kecil}`, `Akun Anda tidak memiliki peran penguji, admin, atau pemantau ${J.kecil}.`,
        h("a", { class: "btn btn-primary", href: "#/", text: "Ke beranda SIPINTAS" }));
    }
    memuat();
    const s = st("beranda", () => ({ tab: J.tahap[0], kartu: Object.fromEntries(J.tahap.map((t) => [t, { page: 1, size: 9 }])) }));
    const rows = await q(SP().from("v_kartu_ujian").select("*").eq("jenis", JENIS).not("peran_saya", "is", null));
    await muatEndorse(rows);
    const aktif = urutTanggal(rows.filter((r) => r.status_ujian === "dijadwalkan"), "tanggal", false);
    const riwayat = urutTanggal(rows.filter((r) => r.status_ujian === "selesai"), "tanggal", true);
    const sk = (r) => r.penilaian_saya_final === true ? "done" : r.penilaian_saya_terkirim === true ? "sent"
      : r.penilaian_saya_final === false ? "draft" : "todo";
    const perlu = aktif.filter((r) => sk(r) !== "done" && sk(r) !== "sent").length;

    const head = kepala(`${J.nama} · Penilaian Saya`, `Penilaian ${J.nama}`,
      perlu ? `Ada ${perlu} penilaian yang menunggu Anda.` : "Tidak ada penilaian yang menunggu. Terima kasih!");
    const stats = h("div", { class: "stats" },
      h("div", { class: "stat warn" }, h("b", { text: aktif.filter((r) => sk(r) === "todo").length }), h("span", { text: "Belum dinilai" })),
      h("div", { class: "stat" }, h("b", { text: aktif.filter((r) => sk(r) === "draft").length }), h("span", { text: "Draf tersimpan" })),
      h("div", { class: "stat" }, h("b", { text: aktif.filter((r) => sk(r) === "done" || sk(r) === "sent").length }), h("span", { text: "Terkirim, ujian berjalan" })),
      h("div", { class: "stat" }, h("b", { text: riwayat.length }), h("span", { text: "Riwayat ujian" })));

    const grup = { riwayat };
    J.tahap.forEach((t) => { grup[t] = aktif.filter((r) => r.tahap === t); });
    // Disertasi punya 8 tahap: tampilkan hanya tahap yang berisi ujian Anda (plus Riwayat)
    const tahapTab = J.tahap.length > 3 ? J.tahap.filter((t) => grup[t].length) : J.tahap;
    const kunciTab = [...tahapTab, "riwayat"];
    if (!kunciTab.includes(s.tab)) s.tab = kunciTab[0];
    const isi = h("div");
    const tabs = h("div", { class: "tabs", role: "tablist" },
      kunciTab.map((k) =>
        h("button", { type: "button", role: "tab", class: s.tab === k ? "active" : "", "aria-selected": String(s.tab === k),
          on: { click: () => { s.tab = k; $$(".tabs button").forEach((b, i) => { const on = kunciTab[i] === k; b.classList.toggle("active", on); b.setAttribute("aria-selected", String(on)); }); isiTab(); } } },
          k === "riwayat" ? "Riwayat & Catatan" : TAHAP[k], h("span", { class: "count", text: grup[k].length }))));

    function isiTab() {
      if (s.tab === "riwayat") return isi.replaceChildren(tabelRiwayat(riwayat));
      const list = grup[s.tab], stp = s.kartu[s.tab];
      if (!list.length) return isi.replaceChildren(h("div", { class: "empty", text: "Tidak ada ujian yang ditugaskan kepada Anda di tahap ini." }));
      isi.replaceChildren(h("div", { class: "grid grid-2" }, potong(list, stp).map((r) => kartuUjian(r, sk(r)))),
        ...(list.length > stp.size ? [pager(list.length, stp, isiTab, [9, 18, 36])] : []));
    }
    const lain = (isPantau || isAdmin) ? h("p", { class: "muted small", style: { marginTop: "18px" } },
      "Anda juga dapat membuka ", isPantau ? h("a", { href: R("/rekap"), text: "rekap nilai" }) : null,
      isPantau && isAdmin ? " dan " : "", isAdmin ? h("a", { href: R("/admin"), text: "halaman admin" }) : null, ".") : null;
    tampil(head, stats, tabs, isi, lain);
    isiTab();
  }

  /** Riwayat ujian: cari, filter peran & tahap, paginasi, Lihat Catatan. */
  function tabelRiwayat(data) {
    const pr = st("riwayat", { page: 1, size: 10, cari: "", peran: "", tahap: "" });
    const tbody = h("tbody"), pagerBox = h("div");
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari NIM, nama, atau tanggal ujian…", value: pr.cari,
      on: { input: (e) => { pr.cari = e.target.value; pr.page = 1; isi(); } } });
    const peran = h("select", { class: "input", on: { change: (e) => { pr.peran = e.target.value; pr.page = 1; isi(); } } },
      h("option", { value: "", text: "Semua peran" }), Object.entries(PERAN).map(([k, v]) => h("option", { value: k, text: v, selected: pr.peran === k })));
    const tahap = h("select", { class: "input", on: { change: (e) => { pr.tahap = e.target.value; pr.page = 1; isi(); } } },
      h("option", { value: "", text: "Semua tahap" }), Object.entries(TAHAP).map(([k, v]) => h("option", { value: k, text: v, selected: pr.tahap === k })));
    function isi() {
      const c = pr.cari.toLowerCase();
      const rows = data.filter((r) => (!c || [r.nim, r.nama, tgl(r.tanggal)].some((x) => String(x || "").toLowerCase().includes(c)))
        && (!pr.peran || r.peran_saya === pr.peran) && (!pr.tahap || r.tahap === pr.tahap));
      const awal = (pr.page - 1) * pr.size;
      tbody.replaceChildren(...(rows.length ? potong(rows, pr).map((r, i) => h("tr", null,
        h("td", { class: "muted", text: awal + i + 1 }), h("td", { class: "nowrap", text: r.nim }), h("td", { style: { fontWeight: 700 }, text: r.nama }),
        h("td", { text: labelTahap(r) }), h("td", { class: "nowrap", text: tgl(r.tanggal) }),
        h("td", null, h("span", { class: "badge", text: r.label_peran_saya || PERAN[r.peran_saya] })),
        h("td", { class: "nowrap" }, h("div", { class: "actions" },
          h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Lihat catatan", on: { click: () => lihatCatatan(r) } }),
          h("a", { class: "btn btn-ghost btn-sm", href: R(`/nilai/${r.ujian_id}`), text: "Nilai saya" }),
          r.penulis_ba_saya && adaBA(r.tahap) ? h("a", { class: "btn btn-ghost btn-sm", href: R(`/ba/${r.ujian_id}`), text: "BA" }) : null,
          tombolEndorse(r)))))
        : [h("tr", null, h("td", { colspan: 7, class: "muted", style: { textAlign: "center", padding: "24px" }, text: "Tidak ada riwayat yang sesuai." }))]));
      pagerBox.replaceChildren(pager(rows.length, pr, isi));
    }
    isi();
    return h("div", null,
      h("div", { class: "toolbar" }, cari, tahap, peran),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["No", "NIM", "Nama", "Tahap", "Tanggal Ujian", "Menguji Sebagai", "Aksi"].map((t) => h("th", { text: t })))), tbody)),
      pagerBox);
  }

  /** Modal "Catatan Revisi" + rekap nilai. */
  async function lihatCatatan(r) {
    const dlg = $("#dialog");
    dlg.classList.add("wide");
    dlg.replaceChildren(h("div", { class: "dlg-body" }, h("span", { class: "spinner" }), h("p", { class: "muted", text: "Memuat catatan…" })));
    dlg.showModal();
    dlg.onclose = () => dlg.classList.remove("wide");
    try {
      const [ring, cat, ujianTA] = await Promise.all([
        q(SP().rpc("ringkasan_nilai", { p_tugas_akhir_id: r.tugas_akhir_id })),
        q(SP().from("catatan_revisi").select("*").eq("ujian_id", r.ujian_id)),
        q(SP().from("ujian").select("id,tahap,percobaan,tanggal,hasil,hasil_teks,catatan_ba").eq("tugas_akhir_id", r.tugas_akhir_id).neq("status", "dibatalkan").order("percobaan")),
      ]);
      const c = cat[0] || {};
      const u = ujianTA.find((x) => x.id === r.ujian_id) || {};
      const hasilLabel = labelHasil(r.tahap, u.hasil) || u.hasil_teks || "—";
      const kotak = (label, v) => [h("div", { class: "note-label", text: label }), h("div", { class: "note-box", text: v || "— tidak ada catatan —" })];
      const lengkapTeks = J.tahap.map((t) => TAHAP[t].toLowerCase()).join(", ").replace(/, ([^,]*)$/, " dan $1");
      const dis = JENIS === "disertasi";
      const skor = dis
        ? J.tahap.map((t) => h("div", null, h("b", { text: f2(ring["nilai_" + t]) }),
            h("span", { text: `${TAHAP[t]}${ring["huruf_" + t] ? " · " + ring["huruf_" + t] : ""}` })))
        : [J.tahap.map((t) => h("div", null, h("b", { text: f2(ring[NILAI_TAHAP[t]]) }), h("span", { text: `${TAHAP[t]} (×${J.bobotTahap[t]})` }))),
           h("div", null, h("b", { text: f2(ring.nilai_ta) }), h("span", { text: "Nilai Akhir" })),
           h("div", null, h("b", { text: ring.huruf || "—" }), h("span", { text: "Huruf" }))];
      let catatan;
      if (dis) catatan = adaBA(r.tahap) ? [kotak("Catatan berita acara", u.catatan_ba)] : [h("p", { class: "muted small", style: { marginTop: "12px" }, text: "Tahap ini tidak memiliki berita acara tersendiri." })];
      else if (r.tahap === "publikasi") catatan = [h("p", { class: "muted small", style: { marginTop: "12px" }, text: "Penilaian naskah publikasi tidak memiliki catatan revisi tersendiri; lihat catatan seminar tesis." })];
      else catatan = [kotak("Catatan revisi judul", c.judul), kotak("Catatan revisi metode penelitian", c.metode),
        kotak("Catatan revisi teknik penulisan", c.penulisan), kotak("Saran-saran lain", c.saran)];
      dlg.replaceChildren(
        h("div", { class: "dlg-body" },
          h("h2", { text: `Catatan ${dis ? "" : "Revisi "}${labelTahap(r)}` }),
          h("dl", { class: "kv" },
            h("dt", { text: "Nama" }), h("dd", { style: { fontWeight: 700 }, text: r.nama }),
            h("dt", { text: "NIM" }), h("dd", { text: r.nim }),
            h("dt", { text: "Tanggal ujian" }), h("dd", { text: tgl(r.tanggal) }),
            h("dt", { text: "Menguji sebagai" }), h("dd", { text: r.label_peran_saya || PERAN[r.peran_saya] || "—" }),
            hasilList(r.tahap).length || u.hasil_teks ? [h("dt", { text: "Hasil" }), h("dd", { text: hasilLabel })] : null),
          h("div", { class: "note-label", text: `Rekapitulasi nilai ${J.kecil}` }),
          h("div", { class: "score-grid" }, skor),
          dis ? h("p", { class: "muted small", text: "Setiap komponen disertasi dinilai sendiri-sendiri (tanpa nilai akhir gabungan). Nilai muncul setelah semua penilai komponen itu mengirim nilai final; nilai < 50 tidak berhuruf." })
            : ring.nilai_ta === null ? h("p", { class: "muted small", text: `Nilai akhir muncul setelah semua penguji ${lengkapTeks} mengirim nilai final.` }) : null,
          catatan),
        h("div", { class: "dlg-foot" }, h("button", { class: "btn btn-primary", type: "button", text: "Tutup", on: { click: () => dlg.close() } })));
    } catch (e) { dlg.close(); toast(pesanError(e), "bad"); }
  }

  function kartuUjian(r, sk) {
    const label = { todo: ["Belum dinilai", "bad"], draft: ["Draf tersimpan", "warn"], done: ["Nilai terkirim", "ok"], sent: ["Terkirim · menunggu musyawarah", "info"] }[sk];
    const aktif = r.status_ujian === "dijadwalkan" && !r.dikunci;
    const tombolNilai = aktif
      ? h("a", { class: "btn btn-primary btn-sm", href: R(`/nilai/${r.ujian_id}`), text: sk === "todo" ? "Lakukan penilaian" : sk === "draft" ? "Lanjutkan draf" : sk === "sent" ? "Previu & musyawarah" : "Lihat nilai saya" })
      : h("a", { class: "btn btn-outline btn-sm", href: R(`/nilai/${r.ujian_id}`), text: "Lihat nilai saya" });
    return h("article", { class: `card exam s-${sk}` },
      h("div", { class: "exam-top" }, h("span", { class: "badge " + label[1], text: label[0] }),
        h("span", { class: "badge dim", text: r.label_peran_saya || PERAN[r.peran_saya] })),
      h("div", null, h("h3", { text: r.nama }), h("span", { class: "nim", text: r.nim })),
      r.judul ? h("p", { class: "judul", text: r.judul }) : null,
      h("div", { class: "meta" },
        h("span", null, "Tahap: ", h("b", { text: labelTahap(r) })),
        h("span", null, "Tanggal: ", h("b", { text: tgl(r.tanggal) })),
        r.ruang ? h("span", null, "Ruang: ", h("b", { text: r.ruang })) : null,
        r.pembimbing ? h("span", null, JENIS === "disertasi" ? "Tim promotor: " : "Pembimbing: ", h("b", { text: r.pembimbing })) : null),
      h("div", { class: "split" },
        progres(Number(r.jumlah_final || 0), Number(r.jumlah_penguji || 3)),
        h("div", { class: "actions" },
          r.link_naskah ? h("a", { class: "btn btn-ghost btn-sm", href: r.link_naskah, target: "_blank", rel: "noopener noreferrer", text: "Naskah ↗" }) : null,
          r.penulis_ba_saya && adaBA(r.tahap) ? h("a", { class: "btn btn-outline btn-sm", href: R(`/ba/${r.ujian_id}`), text: "Berita acara" }) : null,
          tombolEndorse(r),
          tombolNilai)));
  }

  /* ================================================================ ENDORSE → SIRISMA (skripsi & tesis) */
  // Kartu seminar akhir skripsi / naskah publikasi tesis: khusus dosen PEMBIMBING muncul tombol "Endorse skripsi/tesis".
  // sirisma.endorse_ta membuat artikel di SIRISMA: mahasiswa penulis pertama, pembimbing (yang menekan) penulis kedua &
  // corresponding author. Hak & syarat diperiksa ulang di database. Bila schema sirisma belum diekspos, tombol tidak muncul.
  const TAHAP_ENDORSE = { skripsi: "akhir", tesis: "publikasi" };
  const PUB_KE_SIRISMA = {   // sipintas.publikasi (tesis) → saran tipe/indeksasi/status SIRISMA
    jenis: { konferensi_nasional: ["prosiding", "pros_nas"], konferensi_internasional: ["prosiding", "pros_int"], jurnal_nasional: ["jurnal", "non_sinta"],
      jurnal_sinta_5_6: ["jurnal", "sinta5"], jurnal_sinta_3_4: ["jurnal", "sinta3"], jurnal_sinta_1_2: ["jurnal", "sinta2"], jurnal_terakreditasi: ["jurnal", ""], jurnal_internasional: ["jurnal", ""] },
    status: { submitted: "submitted", diterima: "accepted", dipublikasikan: "accepted", dipresentasikan: "presented" },
  };
  let ENDORSE = {};
  const SR = () => DB.schema("sirisma");
  async function muatEndorse(rows) {
    ENDORSE = {};
    const t = TAHAP_ENDORSE[JENIS];
    if (!t) return;
    const ids = Array.from(new Set(rows.filter((r) => r.tahap === t).map((r) => r.tugas_akhir_id)));
    if (!ids.length) return;
    try { (await q(SR().rpc("endorse_info", { p_ta: ids }))).forEach((x) => { ENDORSE[x.tugas_akhir_id] = x; }); }
    catch (e) { console.warn("[SIPINTAS] Info endorse SIRISMA tidak tersedia:", pesanError(e)); }
  }
  async function refSirisma() {
    if (!cache.sirisma) {
      const [ind, st] = await Promise.all([q(SR().from("indeksasi").select("kode,tipe,label,skor_first,aktif").order("urutan")),
        q(SR().from("status_ref").select("tipe,kode,label,urutan").order("urutan"))]);
      cache.sirisma = { ind: ind.filter((x) => x.aktif), st };
    }
    return cache.sirisma;
  }
  /** Tombol/tautan endorse pada kartu (null bila bukan tahap endorse atau bukan pembimbing). */
  function tombolEndorse(r, kecil = true) {
    const t = TAHAP_ENDORSE[JENIS];
    const x = ENDORSE[r.tugas_akhir_id];
    if (!t || r.tahap !== t || !x) return null;
    const sz = kecil ? " btn-sm" : "";
    if (x.artikel_id) {
      return h("a", { class: "btn btn-ghost" + sz, href: `../sirisma/#/artikel/${x.artikel_id}`, target: "_blank", rel: "noopener",
        title: x.judul ? `Artikel SIRISMA: ${x.judul}` : "Sudah di-endorse ke SIRISMA", text: `SIRISMA · ${x.status_label || "di-endorse"} ↗` });
    }
    if (!x.bisa_endorse) return null;
    const b = h("button", { class: "btn btn-gold" + sz, type: "button", text: JENIS === "skripsi" ? "Endorse skripsi" : "Endorse tesis" });
    b.addEventListener("click", () => dialogEndorse(r, x, (baru) => { const el = tombolEndorse(r, kecil); if (el) b.replaceWith(el); return baru; }));
    return b;
  }
  async function dialogEndorse(r, x, setelah) {
    let ref;
    try { ref = await refSirisma(); } catch (e) { toast("SIRISMA belum dapat diakses: " + pesanError(e), "bad"); return; }
    const saranJenis = PUB_KE_SIRISMA.jenis[x.jenis_publikasi] || ["jurnal", ""];
    const st = { tipe: saranJenis[0], indeksasi: saranJenis[1], status: PUB_KE_SIRISMA.status[x.status_publikasi] || "draft" };
    const dlg = $("#dialog");
    const fJudul = h("textarea", { class: "input", rows: 3, "aria-label": "Judul artikel", value: r.judul || "" });
    const fTipe = h("select", { class: "input", "aria-label": "Tipe artikel" }, [["jurnal", "Jurnal"], ["prosiding", "Prosiding"], ["buku", "Buku"]].map(([k, v]) => h("option", { value: k, text: v })));
    const fInd = h("select", { class: "input", "aria-label": "Target indeksasi" });
    const fStatus = h("select", { class: "input", "aria-label": "Status awal" });
    const fVenue = h("input", { class: "input", "aria-label": "Nama jurnal / prosiding", placeholder: "Nama jurnal / prosiding target (opsional)", value: x.nama_venue || "" });
    const thIni = new Date().getFullYear();
    const fTahun = h("select", { class: "input", "aria-label": "Tahun target" }, [thIni, thIni + 1, thIni + 2].map((t) => h("option", { value: t, text: String(t) })));
    const fPend = x.pendamping ? h("input", { type: "checkbox", checked: true }) : null;
    function isi() {
      fTipe.value = st.tipe;
      fInd.replaceChildren(h("option", { value: "", text: "— pilih target indeksasi —" }),
        ...ref.ind.filter((i) => i.tipe === st.tipe).map((i) => h("option", { value: i.kode, selected: i.kode === st.indeksasi, text: `${i.label} · skor first ${i.skor_first}` })));
      const ops = ref.st.filter((s2) => s2.tipe === st.tipe && s2.kode !== "published");
      if (!ops.some((s2) => s2.kode === st.status)) st.status = "draft";
      fStatus.replaceChildren(...ops.map((s2) => h("option", { value: s2.kode, selected: s2.kode === st.status, text: s2.label })));
    }
    fTipe.addEventListener("change", () => { st.tipe = fTipe.value; st.indeksasi = ""; isi(); });
    fInd.addEventListener("change", () => { st.indeksasi = fInd.value; });
    fStatus.addEventListener("change", () => { st.status = fStatus.value; });
    isi();
    const btnOk = h("button", { class: "btn btn-primary", type: "button", text: "Endorse ke SIRISMA" });
    const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
    dlg.classList.add("wide");
    dlg.replaceChildren(
      h("div", { class: "dlg-body" },
        h("h2", { text: `Endorse ${J.kecil} ke SIRISMA` }),
        h("div", { class: "notice info", text: `${r.nama} (${r.nim}) dicatat sebagai penulis pertama; Anda sebagai penulis kedua dan corresponding author. Artikel akan muncul di Monitor Artikel SIRISMA dan menambah potensi skor SINTA prodi.` }),
        h("div", { class: "field" }, h("label", { class: "label", text: "Judul artikel" }), fJudul),
        h("div", { class: "form-grid" },
          h("div", { class: "field" }, h("label", { class: "label", text: "Tipe" }), fTipe),
          h("div", { class: "field" }, h("label", { class: "label", text: "Target indeksasi *" }), fInd),
          h("div", { class: "field" }, h("label", { class: "label", text: "Status awal" }), fStatus),
          h("div", { class: "field" }, h("label", { class: "label", text: "Tahun target" }), fTahun),
          h("div", { class: "field span-all" }, h("label", { class: "label", text: "Jurnal / prosiding target" }), fVenue)),
        fPend ? h("label", { style: { display: "flex", gap: "8px", "align-items": "center", "font-weight": "600" } }, fPend,
          `Sertakan pembimbing lain (${x.pendamping}) sebagai penulis berikutnya`) : null,
        x.status_publikasi === "dipublikasikan" ? h("div", { class: "notice warn", text: "Data publikasi tesis berstatus dipublikasikan: setelah endorse, perbarui status menjadi Published di SIRISMA beserta URL/DOI artikel." }) : null),
      h("div", { class: "dlg-foot" }, btnNo, btnOk));
    const close = () => { dlg.close(); dlg.classList.remove("wide"); };
    btnNo.onclick = close;
    dlg.oncancel = () => dlg.classList.remove("wide");
    btnOk.onclick = async () => {
      if (!st.indeksasi) { fInd.focus(); toast("Pilih target indeksasi.", "bad"); return; }
      btnOk.disabled = true;
      try {
        const id = await q(SR().rpc("endorse_ta", { p_ta: r.tugas_akhir_id, p: { judul: fJudul.value.trim() || null, tipe: st.tipe, indeksasi: st.indeksasi,
          status: st.status, venue: fVenue.value.trim() || null, tahun_target: Number(fTahun.value), pendamping: fPend ? fPend.checked : false } }));
        close();
        const lbl = (ref.st.find((s2) => s2.tipe === st.tipe && s2.kode === st.status) || {}).label || "Draft";
        ENDORSE[r.tugas_akhir_id] = Object.assign({}, x, { artikel_id: id, bisa_endorse: false, status: st.status, status_label: lbl, judul: fJudul.value.trim() });
        setelah && setelah(id);
        toast(`${J.nama} di-endorse ke SIRISMA. Pantau progres artikel di menu Monitor Artikel SIRISMA.`, "ok");
      } catch (e) { btnOk.disabled = false; toast(pesanError(e), "bad"); }
    };
    dlg.showModal();
    fInd.focus();
  }

  /* ================================================================ DATA PUBLIKASI (tesis & disertasi) */
  /**
   * Kartu data publikasi (judul, jenis, status, nama jurnal, tautan) + saran butir "nilai tempat publikasi".
   * bisaUbah: admin atau penilai ujian publikasi yang masih terbuka (diperiksa ulang oleh RPC).
   * ke: nomor naskah (disertasi 1–3; tesis selalu 1). Skor tempat publikasi per jenis tugas akhir.
   */
  async function kartuPublikasi(taId, bisaUbah, onUbah, ke = 1, bernomor = false) {
    const dis = JENIS === "disertasi";
    const [ref, rows] = await Promise.all([refPublikasi(dis ? "disertasi" : "tesis"),
      q(SP().from("v_publikasi").select("*").eq("tugas_akhir_id", taId).eq("ke", ke))]);
    const p = rows[0] || {};
    const statusOpsi = dis ? Object.entries(STATUS_PUB).filter(([k]) => ["diterima", "dipublikasikan"].includes(k)) : Object.entries(STATUS_PUB);
    const fJudul = h("input", { class: "input", value: p.judul || "", readOnly: !bisaUbah, placeholder: dis ? "Judul naskah publikasi" : "Judul artikel di naskah publikasi" });
    const fJenis = h("select", { class: "input", disabled: !bisaUbah },
      h("option", { value: "", text: "— pilih jenis publikasi —" }), ref.jenis.map((j) => h("option", { value: j.kode, text: j.label, selected: p.jenis_publikasi === j.kode })));
    const fStatus = h("select", { class: "input", disabled: !bisaUbah },
      h("option", { value: "", text: "— pilih status —" }), statusOpsi.map(([k, v]) => h("option", { value: k, text: v, selected: p.status_publikasi === k })));
    const fVenue = h("input", { class: "input", value: p.nama_venue || "", readOnly: !bisaUbah, placeholder: "Nama jurnal / konferensi" });
    const fLink = h("input", { class: "input", type: "url", value: p.link_naskah || "", readOnly: !bisaUbah, placeholder: "https://drive.google.com/…" });
    const fBukti = h("input", { class: "input", type: "url", value: p.link_bukti || "", readOnly: !bisaUbah, placeholder: "DOI / LoA (opsional)" });
    const saran = () => ref.skor[fJenis.value + "|" + fStatus.value] ?? null;
    const otomatis = () => (ref.otomatis || {})[fJenis.value + "|" + fStatus.value] ?? null;
    const labelJenis = () => (ref.jenis.find((j) => j.kode === fJenis.value) || {}).label || "";
    [fJenis, fStatus].forEach((f) => f.addEventListener("change", () => onUbah && onUbah(saran(), otomatis())));
    const jejakPub = () => JSON.stringify([fJudul.value.trim(), fJenis.value, fStatus.value, fVenue.value.trim(), fLink.value.trim(), fBukti.value.trim()]);
    let tersimpan = jejakPub();
    // otomatis = simpan diam-diam bersama draf nilai: tautan yang belum lengkap dilewati tanpa pesan galat
    async function simpan(diam = false, otomatis = false) {
      for (const [f, n] of [[fLink, "naskah publikasi"], [fBukti, "bukti"]]) if (f.value.trim() && !/^https:\/\//.test(f.value.trim())) {
        if (otomatis) return false;
        toast(`Tautan ${n} harus diawali https://`, "bad"); return false;
      }
      if (otomatis && jejakPub() === tersimpan) return true;
      try {
        const j = jejakPub();
        const arg = { p_tugas_akhir_id: taId, p_jenis: fJenis.value || null, p_status: fStatus.value || null,
          p_nama_venue: fVenue.value.trim() || null, p_link_naskah: fLink.value.trim() || null, p_link_bukti: fBukti.value.trim() || null,
          p_ke: ke, p_judul: fJudul.value.trim() || null };
        await q(SP().rpc("simpan_publikasi", arg));
        tersimpan = j;
        if (!diam) toast("Data publikasi tersimpan.", "ok");
        return true;
      } catch (e) { if (!otomatis) toast(pesanError(e), "bad"); return false; }
    }
    const el = h("div", { class: "card" },
      h("div", { class: "split" }, h("h2", { text: dis ? `Data publikasi ke-${ke}` : bernomor ? `Data publikasi ${ke}` : "Data publikasi" }),
        bisaUbah ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Simpan data publikasi", on: { click: () => simpan() } }) : null),
      h("div", { class: "form-grid" },
        h("div", { class: "field span-all" }, h("label", { text: dis ? "Judul publikasi" : "Judul artikel (naskah publikasi)" }), fJudul),
        h("div", { class: "field" }, h("label", { text: "Jenis publikasi" }), fJenis),
        h("div", { class: "field" }, h("label", { text: "Status publikasi" }), fStatus),
        h("div", { class: "field span-all" }, h("label", { text: "Nama jurnal / konferensi" }), fVenue),
        h("div", { class: "field" }, h("label", { text: "Tautan naskah publikasi" }), fLink),
        h("div", { class: "field" }, h("label", { text: "Bukti (DOI / LoA)" }), fBukti)));
    return { el, saran, otomatis, simpan, labelJenis, status: () => STATUS_PUB[fStatus.value] || "", venue: () => fVenue.value.trim(),
      judul: () => fJudul.value.trim(), ada: !!rows[0], berubah: () => jejakPub() !== tersimpan };
  }

  /* ================================================================ NILAI */
  async function viewNilai(ujianId, params) {
    memuat();
    const peranAdmin = params.get("peran");
    const kartu = (await q(SP().from("v_kartu_ujian").select("*").eq("ujian_id", ujianId)))[0];
    if (!kartu || kartu.jenis !== JENIS) return halamanError("Ujian tidak ditemukan", "Ujian ini tidak ada atau Anda tidak memiliki akses.", h("a", { class: "btn btn-primary", href: R(), text: "Kembali" }));
    if (peranAdmin && !isAdmin) return halamanError("Tidak diizinkan", "Hanya admin yang dapat menginput nilai atas nama penguji.");
    const peran = peranAdmin || kartu.peran_saya;
    if (!peran) return halamanError("Anda bukan penguji", "Anda tidak tercatat sebagai penguji pada ujian ini.", h("a", { class: "btn btn-primary", href: R(), text: "Kembali" }));

    const [rb, penguji, ujian, musAktif] = await Promise.all([
      rubrik(kartu.tahap),
      q(SP().from("v_penguji").select("*").eq("ujian_id", ujianId)),
      q(SP().from("ujian").select("id,tanggal,jam_mulai,jam_selesai,ruang,status,dikunci").eq("id", ujianId).single()),
      musyawarahAktif(kartu.tahap),
    ]);
    const pg = penguji.find((p) => p.peran === peran);
    const LP = labelPeran(kartu.tahap, peran);
    if (!pg) return halamanError("Penguji belum ditetapkan", `Belum ada dosen untuk peran ${LP}.`);
    let lama = {};
    if (pg.penilaian_id) {
      const items = await q(SP().from("penilaian_item").select("rubrik_id,skor").eq("penilaian_id", pg.penilaian_id));
      const noById = Object.fromEntries(rb.butir.map((b) => [b.id, b.no]));
      items.forEach((i) => { lama[noById[i.rubrik_id]] = i.skor; });
    }
    const terkunci = !!pg.dikunci || ujian.status !== "dijadwalkan" || ujian.dikunci;
    const kembaliKe = peranAdmin ? R(`/admin/ta/${kartu.tugas_akhir_id}`) : R();
    // Musyawarah (seminar akhir skripsi): "Kirim nilai" = terkirim tetapi belum dikunci (bisa dikirim ulang);
    // semua nilai dikunci sekaligus setelah Ketua Tim Penguji membacakan pernyataan dan semua setuju.
    const musyawarah = musAktif && !peranAdmin;
    let sudahKirim = !!pg.dikirim_at && !pg.dikunci;
    let jejakKirim = null;            // isian saat terakhir dikirim (perubahan sesudahnya perlu dikirim ulang)
    const hashIni = location.hash;
    let ubah = false;   // ada isian yang belum tersimpan otomatis (penjaga saat pindah halaman)
    // Draf = cache otomatis: isian (juga sebagian) disimpan ke server beberapa detik setelah berhenti mengetik,
    // sehingga pulih saat halaman dimuat ulang atau dibuka admin. Mengunci tetap hanya lewat "Kirim & kunci".
    const drafManual = !!peranAdmin || !J.drafOtomatisSaja;      // skripsi: dosen tidak punya tombol "Simpan draf"
    const infoSimpan = h("span", { class: "autosave muted small", "aria-live": "polite" });
    let timerSimpan = null, simpanBerjalan = null, jejakTersimpan = null, adaDraf = !!pg.penilaian_id;

    // --- formulir per kelompok
    const kelompok = [];
    rb.butir.forEach((b) => {
      let g = kelompok.find((x) => x.k === b.kelompok);
      if (!g) kelompok.push(g = { k: b.kelompok, butir: [] });
      g.butir.push(b);
    });
    const inputs = {};
    const ringkas = {};
    const hintSaran = {};
    const blok = kelompok.map((g) => {
      const info = rb.bobot[g.k] || { nama: "", bobot: 1 };
      ringkas[g.k] = h("span", { class: "small", text: "Rerata: —" });
      return h("section", { class: "rubric-group" },
        h("header", null, h("span", { text: g.k === "U" ? "Unsur penilaian" : `${g.k}. ${info.nama} (bobot ${Number(info.bobot)})` }), ringkas[g.k]),
        g.butir.map((b) => {
          const inp = h("input", {
            class: "input", type: "number", inputmode: "decimal", min: "0", max: "100", step: "0.01",
            id: "skor-" + b.no, value: lama[b.no] ?? "", readOnly: terkunci, "aria-label": `Skor butir ${b.no}`,
            on: { input: () => { inp.dataset.manual = "1"; hitung(); } },
          });
          inputs[b.no] = inp;
          if (b.saran) hintSaran[b.no] = h("span", { class: "cpmk saran" });
          return h("div", { class: "rubric-row" },
            h("span", { class: "no", text: b.no }),
            h("label", { for: "skor-" + b.no }, b.uraian, h("span", { class: "cpmk", text: b.keterangan || `CPMK ${b.cpmk ?? "-"} · PI ${b.pi ?? "-"}` }), hintSaran[b.no] || null),
            inp);
        }));
    });

    // --- data publikasi (tahap publikasi tesis) + saran butir nilai tempat publikasi
    let pub = null;
    const butirSaran = rb.butir.find((b) => b.saran === "tempat_publikasi");
    // isi otomatis butir lain (tesis: publikasi diterima di jurnal internasional bereputasi / Sinta 1-2 -> 85 = A);
    // hanya bila penguji belum mengisi sendiri; nilai tetap boleh diubah. Berganti jenis/status -> isian otomatis ditarik.
    const infoOtomatis = h("div", { class: "notice info isi-otomatis", hidden: true });
    function terapkanOtomatis(isi) {
      if (!butirSaran || terkunci) return;
      const lain = Object.entries(inputs).filter(([no]) => Number(no) !== Number(butirSaran.no)).map(([, inp]) => inp);
      const otom = (inp) => inp.dataset.otomatis === "1" && inp.dataset.manual !== "1";
      const kosong = lain.every((inp) => inp.value === "" || otom(inp));
      if (isi !== null && kosong) {
        lain.forEach((inp) => { inp.value = isi; inp.dataset.otomatis = "1"; });
        infoOtomatis.textContent = `${pub ? pub.labelJenis() : "Publikasi"} berstatus ${pub ? pub.status().toLowerCase() : "diterima"}: `
          + `butir penilaian terisi otomatis ${isi} (nilai A) sesuai ketentuan publikasi diterima di jurnal internasional bereputasi / Sinta 1–2. Nilai tetap boleh diubah.`;
        infoOtomatis.hidden = false;
      } else {
        if (isi === null) lain.filter(otom).forEach((inp) => { inp.value = ""; delete inp.dataset.otomatis; });
        infoOtomatis.hidden = !(isi !== null && lain.some((inp) => inp.dataset.otomatis === "1"));
      }
      hitung();
    }
    function terapkanSaran(nilai, isi = null) {
      if (!butirSaran) return;
      const inp = inputs[butirSaran.no], hint = hintSaran[butirSaran.no];
      hint.textContent = nilai === null ? "Tidak ada saran untuk jenis/status ini — isi sesuai pertimbangan Anda."
        : `Saran dari tabel tempat publikasi: ${nilai} (boleh diubah).`;
      if (!terkunci && nilai !== null && (inp.value === "" || inp.dataset.manual !== "1")) { inp.value = nilai; hitung(); }
      terapkanOtomatis(isi);
    }
    if (kartu.tahap === "publikasi") {
      pub = await kartuPublikasi(kartu.tugas_akhir_id, !terkunci, terapkanSaran, kartu.ke || 1, duaNaskah(kartu));
      if (inputs[butirSaran && butirSaran.no] && inputs[butirSaran.no].value !== "") inputs[butirSaran.no].dataset.manual = "1";
    }

    // --- komentar, saran, alasan penolakan, rekomendasi hasil per penilai (disertasi; dari form lama)
    const kodeCat = (J.catatanPenilai || {})[kartu.tahap] || "";
    const fCat = {};
    const taCat = (val, ph) => h("textarea", { class: "input", rows: 3, readOnly: terkunci, placeholder: ph, value: val || "" });
    if (kodeCat.includes("k")) fCat.komentar = taCat(pg.komentar, "Komentar atas usulan/naskah dan presentasi");
    if (kodeCat.includes("s")) fCat.saran = taCat(pg.saran, "Saran perbaikan");
    if (kodeCat.includes("a")) fCat.alasan_penolakan = taCat(pg.alasan_penolakan, "Diisi bila merekomendasikan tidak lulus");
    const rekOpsi = kodeCat.includes("r") ? hasilList(kartu.tahap) : [];
    const rekGrup = rekOpsi.length ? h("div", { class: "radio-row", role: "radiogroup", "aria-label": "Rekomendasi hasil" },
      rekOpsi.map(([v, l]) => h("label", null, h("input", { type: "radio", name: "rekomendasi", value: v, checked: pg.rekomendasi_hasil === v, disabled: terkunci }), h("span", { text: l })))) : null;
    const rekNilai = () => { const x = $("input[name=rekomendasi]:checked"); return x ? x.value : null; };
    const kartuCatatan = kodeCat ? h("div", { class: "card" }, h("h2", { text: "Komentar & saran" }),
      h("div", { class: "form-grid" },
        rekGrup ? h("div", { class: "field span-all" }, h("span", { class: "label", text: "Hasil ujian (rekomendasi Anda)" }), rekGrup) : null,
        fCat.komentar ? h("div", { class: "field span-all" }, h("label", { text: "Komentar" }), fCat.komentar) : null,
        fCat.saran ? h("div", { class: "field span-all" }, h("label", { text: "Saran perbaikan" }), fCat.saran) : null,
        fCat.alasan_penolakan ? h("div", { class: "field span-all" }, h("label", { text: "Alasan penolakan" }), fCat.alasan_penolakan) : null),
      h("p", { class: "muted small", style: { marginTop: "8px" }, text: "Hanya terbaca oleh Anda, ketua sidang, dan admin; dipakai untuk berita acara." })) : null;
    const catatanKirim = () => {
      if (!kodeCat) return null;
      const c = Object.fromEntries(Object.entries(fCat).map(([k, f]) => [k, f.value.trim()]));
      if (rekGrup) c.rekomendasi_hasil = rekNilai() || "";
      return c;
    };

    const totalEl = h("b", { text: "—" });
    // Pengingat skala huruf (skripsi & tesis, skala per jenis): legenda batas nilai + huruf untuk nilai yang sedang diisi.
    const skala = J.skalaHuruf ? { daftar: [], chip: {} } : null;
    const hurufEl = h("span", { class: "huruf-live", hidden: true });
    const skalaEl = skala ? h("div", { class: "skala-huruf", "aria-label": `Skala nilai huruf ${J.kecil}` }) : null;
    const angkaID = (x) => Number(x).toLocaleString("id-ID", { maximumFractionDigits: 2 });
    const hurufDari = (n) => (n === null || !skala) ? null : (skala.daftar.find((x) => Number(x.batas_bawah) <= bulat2(n)) || {}).huruf || null;
    if (skala) refNilai(JENIS).then((ref) => {
      skala.daftar = ref.skala;
      skalaEl.replaceChildren(
        h("div", { class: "skala-judul" }, h("b", { text: `Skala nilai huruf ${J.kecil}` }),
          h("span", { class: "muted small", text: " · pengingat saat memberi nilai" })),
        h("div", { class: "skala-chip" }, ref.skala.map((x, i) => {
          const atas = i > 0 ? Number(ref.skala[i - 1].batas_bawah) - 0.01 : null;
          const b = Number(x.batas_bawah);
          const rentang = i === 0 ? `≥ ${angkaID(b)}` : b <= 0 ? `< ${angkaID(ref.skala[i - 1].batas_bawah)}` : `${angkaID(b)} – ${angkaID(atas)}`;
          return (skala.chip[x.huruf] = h("span", { class: "chip-huruf", title: `${x.huruf}: ${rentang}` }, h("b", { text: x.huruf }), h("span", { text: rentang })));
        })),
        h("p", { class: "muted small", style: { margin: "6px 0 0" }, text: `Huruf di samping nilai Anda hanya gambaran. Huruf resmi dihitung dari Nilai Akhir ${J.nama} (gabungan nilai seluruh penguji, ${(() => {
          const bt = J.bobotTahap || { proposal: 1, akhir: 3 };
          const d = (J.urutPreviu || J.tahap).filter((t) => bt[t] != null).map((t) => `${labelBobot(t, duaNaskah(kartu))} ×${bt[t]}`);
          return d.length > 1 ? d.slice(0, -1).join(", ") + " dan " + d[d.length - 1] : d.join("");
        })()}).` }));
      hitung();
    }).catch((e) => console.warn("skala huruf:", e));
    function nilaiSekarang() {
      let lengkap = true, sb = 0, sw = 0;
      kelompok.forEach((g) => {
        const vals = g.butir.map((b) => inputs[b.no].value === "" ? null : Number(inputs[b.no].value));
        const valid = vals.filter((v) => v !== null && v >= 0 && v <= 100);
        g.butir.forEach((b, i) => inputs[b.no].classList.toggle("invalid", vals[i] !== null && !(vals[i] >= 0 && vals[i] <= 100)));
        const rata = valid.length ? valid.reduce((a, c) => a + c, 0) / valid.length : null;
        ringkas[g.k].textContent = "Rerata: " + f2(rata);
        if (valid.length !== g.butir.length) lengkap = false;
        const w = Number((rb.bobot[g.k] || { bobot: 1 }).bobot);
        if (rata !== null) { sb += w * rata; sw += w; }
      });
      return { lengkap, nilai: lengkap && sw ? bulat2(sb / sw) : null };
    }
    function hitung() {
      const { nilai } = nilaiSekarang();
      totalEl.textContent = f2(nilai);
      if (skala) {
        const hr = hurufDari(nilai);
        hurufEl.hidden = !hr; hurufEl.textContent = hr || "";
        Object.entries(skala.chip).forEach(([k, el]) => el.classList.toggle("aktif", k === hr));
      }
      if (previu) previu.segarkan();
    }

    function isianSekarang() {
      const skor = {};
      Object.entries(inputs).forEach(([no, inp]) => {
        const v = inp.value === "" ? null : Number(inp.value);
        if (v !== null && v >= 0 && v <= 100) skor[no] = v;
      });
      return { skor, cat: catatanKirim() };
    }
    const jejak = (x) => JSON.stringify(x);
    async function simpanOtomatis() {
      clearTimeout(timerSimpan); timerSimpan = null;
      if (terkunci) return true;
      if (simpanBerjalan) await simpanBerjalan.catch(() => {});
      if (pub && pub.berubah() && !peranAdmin) await pub.simpan(true, true);   // data publikasi (tesis) ikut tersimpan otomatis
      const isi = isianSekarang();
      const j = jejak(isi);
      if (j === jejakTersimpan) { ubah = !!(pub && pub.berubah() && !peranAdmin); return true; }
      const kosong = !Object.keys(isi.skor).length && !(isi.cat && Object.values(isi.cat).some(Boolean));
      if (kosong && !adaDraf) { jejakTersimpan = j; ubah = false; return true; }
      infoSimpan.textContent = "Menyimpan…"; infoSimpan.className = "autosave muted small";
      const arg = { p_ujian_id: ujianId, p_skor: isi.skor, p_final: false, p_peran: peranAdmin || null };
      if (isi.cat) arg.p_catatan = isi.cat;
      simpanBerjalan = q(SP().rpc("kirim_nilai", arg));
      try {
        await simpanBerjalan;
        jejakTersimpan = j; adaDraf = true;
        if (jejak(isianSekarang()) === j) ubah = false;
        infoSimpan.textContent = "Tersimpan otomatis " + new Date().toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" })
          + (musyawarah && sudahKirim && j !== jejakKirim ? " · perubahan belum dikirim ulang" : musyawarah && sudahKirim ? " · sudah dikirim" : " · belum dikirim");
        return true;
      } catch (e) {
        infoSimpan.textContent = "Gagal menyimpan otomatis — " + pesanError(e); infoSimpan.className = "autosave small bad-text";
        return false;
      } finally { simpanBerjalan = null; }
    }
    function jadwalkanSimpan() {
      if (terkunci) return;
      ubah = true;
      infoSimpan.textContent = "Ada perubahan…"; infoSimpan.className = "autosave muted small";
      clearTimeout(timerSimpan);
      timerSimpan = setTimeout(simpanOtomatis, 1500);
    }

    async function kirim(final) {
      const { lengkap } = nilaiSekarang();
      if (!lengkap) { toast("Lengkapi semua butir dengan angka 0–100.", "bad"); return; }
      if (final && musyawarah) {
        const ok = await dialog({
          title: sudahKirim ? "Kirim ulang nilai?" : "Kirim nilai?",
          body: `Nilai ${LP} untuk ${kartu.nama} dikirim untuk musyawarah dan BELUM dikunci — masih bisa diubah dan dikirim ulang. Setelah ketiga nilai masuk, Ketua Tim Penguji membacakan pernyataan nilai; bila semua penguji setuju, semua nilai dikunci.`,
          ok: sudahKirim ? "Ya, kirim ulang" : "Ya, kirim nilai",
        });
        if (!ok) return;
      } else if (final) {
        const ok = await dialog({
          title: "Kirim & kunci nilai?",
          body: `Nilai ${LP} untuk ${kartu.nama} akan dikirim dan dikunci. Perubahan setelah ini harus melalui admin ${J.kecil}${J.adminKontak ? " (" + J.adminKontak + ")" : ""}. Bila perlu, musyawarahkan dulu lewat Previu Nilai.`,
          ok: "Ya, kirim nilai",
        });
        if (!ok) return;
      }
      const skor = Object.fromEntries(Object.entries(inputs).map(([no, inp]) => [no, Number(inp.value)]));
      try {
        btns.forEach((b) => (b.disabled = true));
        if (pub && !(await pub.simpan(true))) { btns.forEach((b) => (b.disabled = false)); return; }
        const arg = { p_ujian_id: ujianId, p_skor: skor, p_final: final, p_peran: peranAdmin || null };
        const cat = catatanKirim();
        if (cat) arg.p_catatan = cat;
        clearTimeout(timerSimpan); timerSimpan = null;
        if (simpanBerjalan) await simpanBerjalan.catch(() => {});
        const res = await q(SP().rpc("kirim_nilai", arg));
        ubah = false; jejakTersimpan = jejak(isianSekarang());
        if (final && res.menunggu_musyawarah) {
          toast(`Nilai terkirim: ${f2(res.nilai)} — menunggu musyawarah (belum dikunci).`, "ok");
          return viewNilai(ujianId, params);
        }
        toast(final ? `Nilai terkirim: ${f2(res.nilai)}` : `Draf tersimpan (${f2(res.nilai)})`, "ok");
        if (final) location.hash = kembaliKe;
        else viewNilai(ujianId, params);
      } catch (e) {
        toast(pesanError(e), "bad");
        btns.forEach((b) => (b.disabled = false));
      }
    }

    async function unduh() {
      const { lengkap, nilai } = nilaiSekarang();
      if (!lengkap) { toast("Lengkapi semua butir sebelum mengunduh form.", "bad"); return; }
      try {
        const f = JENIS === "disertasi" ? formDisertasi : JENIS === "tesis" ? formTesis : formSkripsi;
        await f({ kartu, rb, pg, ujian, nilai, v: (no) => inputs[no].value, pub, peran, cat: catatanKirim() || {} });
      } catch (e) { toast("Gagal membuat dokumen: " + pesanError(e), "bad"); }
    }

    const btnDraf = h("button", { class: "btn btn-outline", type: "button", text: "Simpan draf", on: { click: () => kirim(false) } });
    const btnKirim = h("button", { class: "btn btn-primary", type: "button", text: musyawarah ? (pg.dikirim_at ? "Kirim ulang nilai" : "Kirim nilai") : "Kirim & kunci nilai", on: { click: () => kirim(true) } });
    /** Ketua: sebelum membacakan pernyataan, nilai Ketua yang lengkap tetapi belum (ulang) terkirim ikut dikirim (tidak mengunci). */
    async function kirimSebelumPernyataan() {
      if (terkunci || !musyawarah || !nilaiSekarang().lengkap) return;
      if (sudahKirim && jejakKirim !== null && jejak(isianSekarang()) === jejakKirim) return;
      clearTimeout(timerSimpan); timerSimpan = null;
      if (simpanBerjalan) await simpanBerjalan.catch(() => {});
      const skor = Object.fromEntries(Object.entries(inputs).map(([no, inp]) => [no, Number(inp.value)]));
      const arg = { p_ujian_id: ujianId, p_skor: skor, p_final: true, p_peran: null };
      const cat = catatanKirim();
      if (cat) arg.p_catatan = cat;
      await q(SP().rpc("kirim_nilai", arg));
      jejakKirim = jejakTersimpan = jejak(isianSekarang()); sudahKirim = true; ubah = false;
      btnKirim.textContent = "Kirim ulang nilai";
      infoSimpan.textContent = "Nilai Anda terkirim " + new Date().toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" });
      toast("Nilai Anda (Ketua) ikut dikirim untuk musyawarah.", "ok");
    }
    const btnDoc = h("button", { class: "btn btn-ghost", type: "button", text: "Unduh form (.docx)", on: { click: unduh } });
    const btns = [btnDraf, btnKirim];

    // --- Previu nilai (skripsi & tesis, tahap J.previu): bahan musyawarah huruf sebelum nilai dikirim & dikunci
    const urutPreviu = J.previu && kartu.tahap === J.previu ? (J.urutPreviu || J.tahap)
      : J.previuTahap && J.previuTahap[kartu.tahap] ? J.previuTahap[kartu.tahap] : null;
    const previuTunggal = !!urutPreviu && urutPreviu.length === 1;      // previu satu tahap (proposal skripsi/tesis, naskah publikasi tesis)
    const mbrKartu = duaNaskah(kartu);
    const judulPreviu = previuTunggal
      ? `${(TAHAP[urutPreviu[0]] + (urutPreviu[0] === "publikasi" && mbrKartu ? " " + (kartu.ke || 1) : "")).replace(/^Seminar /, "")} ${J.nama}` : J.nama;
    const previu = urutPreviu ? panelPreviu() : null;
    function panelPreviu() {
      let data = null, ref = null;
      const isi = h("div", { class: "previu-isi" },
        h("p", { class: "muted small", text: `Tampilkan nilai seluruh penguji (final maupun draf) beserta ${previuTunggal ? "nilai " + TAHAP[urutPreviu[0]].toLowerCase() : "nilai akhir"} dan huruf — untuk musyawarah sebelum nilai dikirim. Isian Anda yang belum disimpan ikut dihitung.` }));
      const btn = h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Lihat previu nilai", on: { click: muat } });
      const sayaKetua = peran === "ketua" && !peranAdmin;
      // Pernyataan = tugas Ketua Sidang saja: Penguji 1/2 dan admin (input atas nama) tidak melihat tombolnya
      const btnPernyataan = musAktif && sayaKetua ? h("button", { class: "btn btn-sm btn-primary", type: "button",
        text: "Bacakan pernyataan nilai",
        title: "Pernyataan nilai yang dibacakan Ketua Tim Penguji; bila semua setuju, nilai dikunci",
        on: { click: () => bukaPernyataan(ujianId, {
          sebelum: kirimSebelumPernyataan,
          baKe: kartu.penulis_ba_saya ? R(`/ba/${ujianId}`) : null,
          setelah: () => $("#dialog").addEventListener("close", () => { if (location.hash === hashIni) viewNilai(ujianId, params); }, { once: true }),
        }) } }) : null;
      async function muat() {
        btn.disabled = true;
        try {
          const [p, r] = await Promise.all([q(SP().rpc("previu_nilai", { p_ujian_id: ujianId })), ref || refNilai(JENIS)]);
          data = p; ref = r; btn.textContent = "Muat ulang"; gambar();
        } catch (e) { toast(pesanError(e), "bad"); } finally { btn.disabled = false; }
      }
      function gambar() {
        const live = nilaiSekarang().nilai;
        const kolom = [], ket = [];
        let sementara = false;
        const naTahap = {};
        // tesis MBR: Naskah Publikasi 1 & 2 jadi dua kolom, masing-masing setengah bobot publikasi (= rata-rata x 1)
        const mbr = duaNaskah(data) || mbrKartu;
        const urut = urutPreviu.flatMap((tp) => tp === "publikasi" && mbr && !previuTunggal ? [1, 2].map((ke) => ({ tp, ke, bagi: 2 }))
          : [{ tp, ke: tp === "publikasi" && previuTunggal ? (kartu.ke || 1) : 1, bagi: 1 }]);
        const kunci = (it) => `${it.tp}|${it.ke}`;
        const namaIt = (it) => TAHAP[it.tp] + (it.tp === "publikasi" && mbr ? ` ${it.ke}` : "");
        urut.forEach((it) => {
          const tp = it.tp;
          const u = (data.ujian || []).find((x) => x.tahap === tp && (x.ke || 1) === it.ke);
          const bobot = ref.peran.filter((b) => b.tahap === tp).sort((a, b) => PERAN_URUT.indexOf(a.peran) - PERAN_URUT.indexOf(b.peran));
          let sb = 0, sw = 0, lengkap = !!u && bobot.length > 0;
          const sel = bobot.map((b) => {
            const n = u && (u.nilai || []).find((x) => x.peran === b.peran);
            let v = n && n.nilai != null ? Number(n.nilai) : null, st = n && n.dikunci ? "final" : n && n.terkirim ? "terkirim" : n && n.ada ? "draf" : "belum";
            if (u && u.ujian_id === ujianId && b.peran === peran && !pg.dikunci && !terkunci) {
              v = live;
              st = v === null ? "belum" : musyawarah && sudahKirim && jejakKirim !== null && jejak(isianSekarang()) === jejakKirim ? "terkirim" : "isian";
            }
            if (st !== "final") sementara = true;
            if (v === null) lengkap = false; else { sb += Number(b.bobot) * v; sw += Number(b.bobot); }
            const label = J.previuPeran ? J.previuPeran[b.peran] : labelPeran(tp, b.peran).replace(/ \(Pembimbing\)$/, "");
            return { label, v, st, saya: u && u.ujian_id === ujianId && b.peran === peran };
          });
          naTahap[kunci(it)] = lengkap && sw ? Math.round((sb / sw) * 1e4) / 1e4 : null;   // sama dengan v_nilai_ujian (4 desimal)
          kolom.push({ tp, key: kunci(it), judul: namaIt(it) + (u && u.percobaan > 1 ? ` (percobaan ke-${u.percobaan})` : ""), sel, ada: !!u });
          if (!u) ket.push(`${namaIt(it)} belum ada.`);
        });
        const wt = (tp) => Number((ref.tahap.find((b) => b.tahap === tp) || {}).bobot || J.bobotTahap[tp] || 1);
        const wIt = (it) => wt(it.tp) / it.bagi;
        const na = urut.every((it) => naTahap[kunci(it)] !== null)
          ? bulat2(urut.reduce((a, it) => a + wIt(it) * naTahap[kunci(it)], 0) / urut.reduce((a, it) => a + wIt(it), 0)) : null;
        const totalBobot = urut.reduce((a, it) => a + wIt(it), 0);
        const huruf = na === null ? null : (ref.skala.find((x) => Number(x.batas_bawah) <= na) || {}).huruf || "—";
        const lencana = { final: ["ok", "final"], terkirim: ["info", "terkirim"], draf: ["warn", "draf"], isian: ["warn", "isian Anda"], belum: ["dim", "belum"] };
        const uIni = (data.ujian || []).find((x) => x.ujian_id === ujianId);
        const nTerkirim = uIni ? (uIni.nilai || []).filter((x) => x.terkirim).length : 0;
        const infoMus = musAktif && uIni ? h("div", { class: "notice " + (uIni.musyawarah ? "ok" : "info"), style: { marginTop: "10px" } },
          uIni.musyawarah ? `Disepakati dalam musyawarah pada ${tglJam(uIni.musyawarah.disepakati_at)}${uIni.musyawarah.cara === "otomatis" ? " (otomatis saat ujian ditutup)" : ""}; semua nilai terkunci.`
            : [h("b", { text: `Musyawarah: ${nTerkirim} dari ${(uIni.nilai || []).length} nilai ${TAHAP[kartu.tahap]} terkirim. ` }),
              nTerkirim >= (uIni.nilai || []).length ? (sayaKetua ? "Silakan bacakan pernyataan nilai." : "Menunggu Ketua Tim Penguji membacakan pernyataan nilai.") : "Pernyataan dibacakan Ketua setelah semua nilai terkirim."]) : null;
        const td = (c) => h("td", { class: "num" + (c.saya ? " saya" : "") },
          h("div", { class: "angka", text: f2(c.v) }), h("span", { class: "badge " + lencana[c.st][0], text: lencana[c.st][1] }));
        isi.replaceChildren(
          h("div", { class: "table-wrap" }, h("table", { class: "table previu-tabel" },
            h("thead", null,
              h("tr", null, kolom.map((k) => h("th", { colspan: k.sel.length + (previuTunggal ? 0 : 1), class: "grup", text: k.judul })),
                h("th", { rowspan: 2, class: "grup akhir", text: "Nilai " + (previuTunggal ? judulPreviu : "Akhir " + J.nama) }), h("th", { rowspan: 2, class: "grup akhir", text: "Huruf" })),
              h("tr", null, kolom.map((k) => [...k.sel.map((c) => h("th", { class: "num", text: c.label })), previuTunggal ? null : h("th", { class: "num na", text: "NA" })]))),
            h("tbody", null, h("tr", null,
              kolom.map((k) => [...k.sel.map(td), previuTunggal ? null : h("td", { class: "num na", text: f2(naTahap[k.key] === null ? null : bulat2(naTahap[k.key])) })]),
              h("td", { class: "num akhir", text: f2(na) }), h("td", { class: "num akhir huruf", text: huruf || "—" }))))),
          h("p", { class: "muted small", style: { marginTop: "8px" } },
            previuTunggal ? `Nilai ${judulPreviu} = ${J.rumus}. ` : `NA tahap = ${J.rumus}; Nilai Akhir = (${urut.map((it) => `${angkaID(wIt(it))} × NA ${namaIt(it)}`).join(" + ")}) / ${angkaID(totalBobot)}${mbr ? ` (Magister by Research jalur prosiding: ${TAHAP.publikasi} 1 & 2 dirata-rata)` : ""}. `,
            `Huruf ${J.kecil}: ${ref.skala.filter((x) => Number(x.batas_bawah) > 0).map((x) => `${x.huruf} ≥ ${Number(x.batas_bawah)}`).join(", ")}, selain itu E. `,
            sementara ? h("b", { text: musAktif ? "Belum terkunci — nilai masih dapat diubah sampai disepakati. " : "Masih sementara — ada nilai draf/isian yang belum dikirim. " }) : "Semua nilai sudah final. ",
            previuTunggal ? `Huruf ini hanya gambaran; huruf resmi dari Nilai Akhir ${J.nama} (${(J.urutPreviu || J.tahap).map((tp) => `${labelBobot(tp, mbr)} ×${wt(tp)}`).join(", ")}). ` : "",
            ket.join(" ")),
          infoMus);
      }
      return {
        el: h("section", { class: "card previu", style: { marginTop: "16px" } },
          h("div", { class: "card-head" }, h("h2", { text: "Previu Nilai " + judulPreviu }), h("div", { class: "actions" }, btnPernyataan, btn)), isi),
        segarkan: () => { if (data) gambar(); },
      };
    }

    const status = pg.dikunci && musAktif && kartu.disepakati_at
      ? h("div", { class: "notice ok" }, `Nilai sudah disepakati dalam musyawarah pada ${tglJam(kartu.disepakati_at)} dan terkunci. Silakan kembali ke beranda. Hubungi admin ${J.kecil}${J.adminKontak ? " (" + J.adminKontak + ")" : ""} bila perlu koreksi.`)
      : pg.dikunci
      ? h("div", { class: "notice ok" }, `Nilai sudah terkirim dan terkunci${pg.dikirim_at ? " pada " + tgl(pg.dikirim_at.slice(0, 10)) : ""}. Hubungi admin ${J.kecil}${J.adminKontak ? " (" + J.adminKontak + ")" : ""} bila perlu koreksi.`)
      : terkunci ? h("div", { class: "notice warn", text: "Ujian sudah ditutup; nilai tidak dapat diubah." })
        : musyawarah && pg.terkirim ? h("div", { class: "notice info" }, h("b", { text: "Nilai Anda sudah dikirim — menunggu musyawarah. " }),
          `Dikirim ${tglJam(pg.dikirim_at)}. Nilai belum dikunci: bila perlu, ubah lalu klik “Kirim ulang nilai”. Setelah ketiga nilai masuk, Ketua Tim Penguji membacakan pernyataan nilai; bila semua setuju, nilai dikunci dan Anda dapat kembali ke beranda.`)
        : musyawarah && pg.dikirim_at ? h("div", { class: "notice warn" }, h("b", { text: "Ada perubahan setelah nilai dikirim. " }),
          "Klik “Kirim ulang nilai” agar perubahan ikut dalam musyawarah.")
        : pg.penilaian_id ? h("div", { class: "notice info", text: `Isian sebelumnya dipulihkan (tersimpan otomatis, belum dikirim). Lanjutkan, lalu klik “${musyawarah ? "Kirim nilai" : "Kirim & kunci nilai"}”${musyawarah ? "." : " setelah musyawarah."}` })
        : musyawarah ? h("div", { class: "notice info", text: `${TAHAP[kartu.tahap]}: nilai yang Anda kirim belum dikunci dan masih bisa dikirim ulang. Semua nilai dikunci bersama setelah Ketua Tim Penguji membacakan pernyataan nilai dan semua penguji setuju.` })
        : null;

    tampil(
      kembali(kembaliKe, peranAdmin ? `Kembali ke detail ${J.kecil}` : "Kembali ke daftar penilaian"),
      kepala(`${J.nama} · ${labelTahap(kartu)}`, kartu.nama, `${kartu.nim} · ${LP}${peranAdmin ? " · " + pg.nama_gelar : ""}`,
        peranAdmin ? h("span", { class: "mode-admin", text: "Mode admin: input atas nama penguji" }) : null),
      h("div", { class: "card" },
        h("dl", { class: "kv" },
          h("dt", { text: "Judul" }), h("dd", { text: kartu.judul || "—" }),
          h("dt", { text: JENIS === "disertasi" ? "Tim promotor" : "Pembimbing" }), h("dd", { text: kartu.pembimbing || "—" }),
          h("dt", { text: "Jadwal" }), h("dd", { text: `${tgl(ujian.tanggal)}${ujian.jam_mulai ? ", " + jam(ujian.jam_mulai) + (ujian.jam_selesai ? "–" + jam(ujian.jam_selesai) : "") + " WIB" : ""}${ujian.ruang ? " · " + ujian.ruang : ""}` }),
          h("dt", { text: kartu.tahap === "publikasi" ? "Naskah publikasi" : "Naskah" }),
          h("dd", null, kartu.link_naskah ? h("a", { href: kartu.link_naskah, target: "_blank", rel: "noopener noreferrer", text: "Buka di Google Drive ↗" }) : "—"),
          h("dt", { text: "Skala" }), h("dd", { text: "Setiap butir diisi 0 (minimum) hingga 100 (maksimum). " + teksRumus(rb) }))),
      pub ? pub.el : null,
      h("div", { style: { marginTop: "16px" } }, status, skalaEl, infoOtomatis, blok),
      kartuCatatan,
      previu ? previu.el : null,
      h("div", { class: "scorebar" },
        h("span", { class: "total" }, "Nilai " + LP + ":", totalEl, hurufEl),
        h("div", { class: "actions" }, terkunci ? null : infoSimpan, btnDoc, terkunci || !drafManual ? null : btnDraf, terkunci ? null : btnKirim)));
    if (pub) terapkanSaran(pub.saran(), pub.otomatis());
    hitung();
    if (!terkunci) {
      jejakTersimpan = jejak(isianSekarang());                      // isian yang baru dimuat = sudah tersimpan
      if (musyawarah && pg.terkirim) jejakKirim = jejakTersimpan;
      if (musyawarah) {                // nilai dikunci Ketua (musyawarah) → halaman ini ikut terkunci tanpa dimuat ulang
        const pantauKunci = setInterval(async () => {
          if (location.hash !== hashIni) return clearInterval(pantauKunci);
          if (document.hidden || $("#dialog").open) return;
          try {
            const r = await q(SP().from("v_penguji").select("dikunci").eq("ujian_id", ujianId).eq("peran", peran));
            if (r[0] && r[0].dikunci) {
              clearInterval(pantauKunci); clearTimeout(timerSimpan); timerSimpan = null; ubah = false;
              toast("Nilai telah disepakati dalam musyawarah dan dikunci. Silakan kembali ke beranda.", "ok");
              if (location.hash === hashIni) viewNilai(ujianId, params);
            }
          } catch (_) { /* coba lagi di putaran berikut */ }
        }, 15000);
      }
      const tandai = (e) => { if (e.isTrusted) ubah = true; };
      if (pub && drafManual) { pub.el.addEventListener("input", tandai); pub.el.addEventListener("change", tandai); }
      else if (pub) {             // tanpa tombol draf: data publikasi juga tersimpan otomatis
        pub.el.addEventListener("input", (e) => { if (e.isTrusted) jadwalkanSimpan(); });
        pub.el.addEventListener("change", (e) => { if (e.isTrusted) jadwalkanSimpan(); });
      }
      [...blok, kartuCatatan].filter(Boolean).forEach((el) => {
        el.addEventListener("input", (e) => { if (e.isTrusted) jadwalkanSimpan(); });
        el.addEventListener("change", (e) => { if (e.isTrusted) jadwalkanSimpan(); });
      });
      const simpanSegera = () => { if (timerSimpan || ubah) simpanOtomatis(); };
      document.addEventListener("visibilitychange", function cekTersembunyi() {
        if (!document.body.contains(totalEl)) return document.removeEventListener("visibilitychange", cekTersembunyi);
        if (document.visibilityState === "hidden") simpanSegera();
      });
      jagaUbah({ aktif: () => ubah || !!timerSimpan || !!simpanBerjalan, simpan: simpanOtomatis, batal: () => { ubah = false; clearTimeout(timerSimpan); timerSimpan = null; } });
    }
  }

  /** Bobot peran, bobot tahap, dan skala huruf per jenis (jarang berubah → disimpan selama sesi). */
  const cacheRef = {};
  function refNilai(jenis) {
    return cacheRef[jenis] ||= Promise.all([
      q(SP().from("bobot_peran").select("tahap,peran,bobot").eq("jenis", jenis)),
      q(SP().from("bobot_tahap").select("tahap,bobot").eq("jenis", jenis)),
      q(SP().from("skala_huruf").select("huruf,batas_bawah").eq("jenis", jenis).order("batas_bawah", { ascending: false })),
    ]).then(([peran, tahap, skala]) => ({ peran, tahap, skala })).catch((e) => { delete cacheRef[jenis]; throw e; });
  }

  /* --------------------------------------------------- dokumen form nilai */
  async function formSkripsi({ kartu, rb, pg, ujian, nilai, v, peran }) {
    const D = window.SipintasDokumen;
    if (kartu.tahap === "proposal") {
      const data = { Rata: D.f2(nilai), NamaDosen: pg.nama_gelar, Nama: kartu.nama, NIM: kartu.nim, Pembimbing: kartu.pembimbing || "",
        JudulProposalSkripsi: kartu.judul || "", HariTanggal: ujian.tanggal ? `${D.hariIndo(ujian.tanggal)}, ${D.tglIndo(ujian.tanggal)}` : "",
        Tanggal: D.tglIndo(new Date()), JamAwal: jam(ujian.jam_mulai), JamAkhir: jam(ujian.jam_selesai), Ruang: ujian.ruang || "" };
      rb.butir.forEach((b) => { data["Skor" + b.no] = v(b.no); });
      return D.buat("1_Form Penilaian Proposal Skripsi.docx", data, `Penilaian Proposal Skripsi - ${kartu.nama} - ${PERAN[peran]}`);
    }
    const sum = (k) => rb.butir.filter((b) => b.kelompok === k).reduce((a, b) => a + Number(v(b.no)), 0);
    const cnt = (k) => rb.butir.filter((b) => b.kelompok === k).length;
    const data = { Rerata: D.f2(nilai), NamaDosen: pg.nama_gelar, Nama: kartu.nama, NIM: kartu.nim, Pembimbing: kartu.pembimbing || "",
      JudulSkripsi: kartu.judul || "", Tanggal: D.tglIndo(new Date()) };
    const idx = {};
    rb.butir.forEach((b) => { idx[b.kelompok] = (idx[b.kelompok] || 0) + 1; data[`Skor${b.kelompok}${idx[b.kelompok]}`] = v(b.no); });
    ["A", "B", "C"].forEach((k) => { data["Jumlah" + k] = D.f2(sum(k)); data["Rata" + k] = D.f2(sum(k) / cnt(k)); });
    data.JumlahTotal = D.f2(2 * sum("A") / cnt("A") + 2 * sum("B") / cnt("B") + sum("C") / cnt("C"));
    return D.buat("2_Form Penilaian Ujian Skripsi.docx", data, `Penilaian Seminar Akhir Skripsi - ${kartu.nama} - ${PERAN[peran]}`);
  }

  async function formTesis({ kartu, rb, pg, nilai, v, pub, peran }) {
    const D = window.SipintasDokumen;
    const base = { Nama: kartu.nama, NIM: kartu.nim, Pembimbing: kartu.pembimbing || "", Rata: D.f2(nilai),
      Tanggal: D.tglIndo(new Date()), NamaDosen: pg.nama_gelar };
    const nama = `${TAHAP[kartu.tahap]} - ${kartu.nama} - ${PERAN[peran]}`;
    if (kartu.tahap === "akhir") {
      const data = { ...base, JudulTesis: kartu.judul || "" };
      const idx = {};
      ["A", "B", "C", "D"].forEach((k) => {
        const bs = rb.butir.filter((b) => b.kelompok === k);
        const jumlah = bs.reduce((a, b) => a + Number(v(b.no)), 0);
        data["Jumlah_" + k] = D.f2(jumlah); data["Rata_" + k] = bs.length ? D.f2(jumlah / bs.length) : "";
      });
      rb.butir.forEach((b) => { idx[b.kelompok] = (idx[b.kelompok] || 0) + 1; data[`Skor_${b.kelompok}${idx[b.kelompok]}`] = v(b.no); });
      return D.buat("tesis/1_Form_Penilaian_Seminar_Tesis.docx", data, `Penilaian ${nama}`);
    }
    const data = { ...base };
    rb.butir.forEach((b) => { data["Skor" + b.no] = v(b.no); });
    if (kartu.tahap === "proposal") {
      data.JudulProposalTesis = kartu.judul || "";
      return D.buat("tesis/1_Form_Penilaian_Proposal_Tesis.docx", data, `Penilaian ${nama}`);
    }
    Object.assign(data, { JudulTesis: kartu.judul || "", jenisPublikasi: pub ? pub.labelJenis() : "", statusPublikasi: pub ? pub.status() : "",
      namaPublikasi: pub ? pub.venue() : "" });
    return D.buat("tesis/1_Form_Penilaian_Publikasi_Tesis.docx", data, `Penilaian ${nama}`);
  }

  /** Form penilaian disertasi (template lama sipintas/disertasi/*.docx). */
  async function formDisertasi({ kartu, rb, pg, nilai, v, pub, cat }) {
    const D = window.SipintasDokumen;
    const data = { Nama: kartu.nama, NIM: kartu.nim, Tanggal: D.tglIndo(new Date()), Rata: D.f2(nilai), NamaDosen: pg.nama_gelar,
      JudulProposal: kartu.judul || "", JudulDisertasi: kartu.judul || "",
      HasilUjian: labelHasil(kartu.tahap, cat.rekomendasi_hasil), Komentar: cat.komentar || "", Saran: cat.saran || "", Alasan: cat.alasan_penolakan || "" };
    rb.butir.forEach((b) => { data["Skor" + b.no] = v(b.no); });
    if (kartu.tahap === "publikasi") {
      const t = (await q(SP().from("tugas_akhir").select("judul_akhir,judul_proposal").eq("id", kartu.tugas_akhir_id)))[0] || {};
      data.JudulDisertasi = t.judul_akhir || t.judul_proposal || "";
    }
    if (kartu.tahap === "publikasi") Object.assign(data, { judulPublikasi: pub ? pub.judul() : "", namaPublikasi: pub ? pub.venue() : "",
      jenisPublikasi: pub ? pub.labelJenis() : "", statusPublikasi: pub ? pub.status() : "", Publikasike: String(kartu.ke || 1) });
    return D.buat("disertasi/" + J.formNilai[kartu.tahap], data, `Penilaian ${labelTahap(kartu)} - ${kartu.nama} - ${labelPeran(kartu.tahap, pg.peran)}`);
  }

  /* ================================================================ BERITA ACARA */
  async function viewBA(ujianId) {
    if (JENIS === "disertasi") return viewBADisertasi(ujianId);
    memuat();
    const kartu = (await q(SP().from("v_kartu_ujian").select("*").eq("ujian_id", ujianId)))[0];
    if (!kartu || kartu.jenis !== JENIS) return halamanError("Ujian tidak ditemukan", "Ujian ini tidak ada atau Anda tidak memiliki akses.");
    const ketua = kartu.peran_saya === "ketua";
    if (!ketua && !isPantau) return halamanError("Tidak diizinkan", `Berita acara hanya untuk ${PERAN.ketua.toLowerCase()}, admin, dan pemantau.`);
    await muatEndorse([kartu]);
    const [ujian, penguji, nilai, catatan] = await Promise.all([
      q(SP().from("ujian").select("*").eq("id", ujianId).single()),
      q(SP().from("v_penguji").select("*").eq("ujian_id", ujianId)),
      q(SP().from("v_nilai_ujian").select("*").eq("ujian_id", ujianId)),
      q(SP().from("catatan_revisi").select("*").eq("ujian_id", ujianId)),
    ]);
    let nu = nilai[0] || {};
    const cr = catatan[0] || {};
    const bisaUbah = (ketua || isAdmin) && !ujian.dikunci;
    let pgBy = Object.fromEntries(penguji.map((p) => [p.peran, p]));
    const adaHasil = HASIL[kartu.tahap].length > 0;
    const adaRevisi = kartu.tahap !== "publikasi";

    const opsiJam = (val) => {
      const s = h("select", { class: "input", disabled: !bisaUbah });
      s.append(h("option", { value: "", text: "—" }));
      for (let m = 7 * 60; m <= 20 * 60; m += 30) {
        const t = `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
        s.append(h("option", { value: t, text: t + " WIB", selected: jam(val) === t }));
      }
      return s;
    };
    const fJamMulai = opsiJam(ujian.jam_mulai), fJamSelesai = opsiJam(ujian.jam_selesai);
    const fRuang = h("input", { class: "input", list: "daftarRuang", value: ujian.ruang || "", readOnly: !bisaUbah, placeholder: "Pilih / ketik ruang" });
    const daftarRuang = h("datalist", { id: "daftarRuang" }, RUANG.map((r) => h("option", { value: r })));
    const hasil = h("div", { class: "radio-row", role: "radiogroup", "aria-label": "Hasil" },
      HASIL[kartu.tahap].map(([v, l]) => h("label", null,
        h("input", { type: "radio", name: "hasil", value: v, checked: ujian.hasil === v, disabled: !bisaUbah }), h("span", { text: l }))));
    const ta = (val, ph) => h("textarea", { class: "input", rows: 3, readOnly: !bisaUbah, placeholder: ph, value: val || "" });
    const fJudul = ta(cr.judul, "Usulan judul baru (kosongkan bila tidak ada)"), fMetode = ta(cr.metode, "Catatan metode penelitian"),
      fTulis = ta(cr.penulisan, "Catatan teknik penulisan"), fSaran = ta(cr.saran, "Saran-saran lain");

    // Catatan revisi tersimpan otomatis (2 detik setelah berhenti mengetik), agar tidak hilang saat halaman dimuat ulang
    const infoCatatan = h("span", { class: "muted small", "aria-live": "polite" });
    const isiCatatan = () => [fJudul, fMetode, fTulis, fSaran].map((f) => f.value.trim() || null);
    let jejakCatatan = JSON.stringify(isiCatatan()), timerCatatan = null, catatanJalan = null;
    async function simpanCatatan(diam) {
      clearTimeout(timerCatatan); timerCatatan = null;
      if (catatanJalan) await catatanJalan.catch(() => {});
      const isi = isiCatatan(), j = JSON.stringify(isi);
      if (j === jejakCatatan) return;
      infoCatatan.textContent = "Menyimpan catatan…";
      catatanJalan = q(SP().rpc("simpan_catatan_revisi", { p_ujian_id: ujianId, p_judul: isi[0], p_metode: isi[1], p_penulisan: isi[2], p_saran: isi[3] }));
      try {
        await catatanJalan; jejakCatatan = j;
        infoCatatan.textContent = `Catatan tersimpan otomatis ${new Date().toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit" })}`;
      } catch (e) {
        infoCatatan.textContent = "Catatan belum tersimpan — klik Simpan.";
        if (!diam) throw e;
      } finally { catatanJalan = null; }
    }
    if (bisaUbah && adaRevisi) {
      [fJudul, fMetode, fTulis, fSaran].forEach((f) => f.addEventListener("input", () => {
        clearTimeout(timerCatatan); infoCatatan.textContent = "Ada perubahan catatan…";
        timerCatatan = setTimeout(() => simpanCatatan(true), 2000);
      }));
      const simpanSaatPergi = () => { if (timerCatatan) simpanCatatan(true); };
      window.addEventListener("hashchange", simpanSaatPergi, { once: true });
      window.addEventListener("pagehide", simpanSaatPergi, { once: true });
    }

    async function simpan() {
      try {
        const hs = $("input[name=hasil]:checked");
        await q(SP().rpc("simpan_berita_acara", { p_ujian_id: ujianId, p_jam_mulai: fJamMulai.value || null, p_jam_selesai: fJamSelesai.value || null,
          p_ruang: fRuang.value.trim() || null, p_hasil: hs ? hs.value : null }));
        if (adaRevisi) { jejakCatatan = null; await simpanCatatan(false); }
        toast(adaRevisi ? "Berita acara & catatan revisi tersimpan." : "Berita acara tersimpan.", "ok");
      } catch (e) { toast(pesanError(e), "bad"); }
    }

    function dataBA() {
      const D = window.SipintasDokumen;
      const hs = $("input[name=hasil]:checked");
      return {
        D, hasilLabel: hs ? HASIL[kartu.tahap].find(([v]) => v === hs.value)[1] : "",
        umum: { Nama: kartu.nama, NIM: kartu.nim, Pembimbing: kartu.pembimbing || "", Hari: D.hariIndo(ujian.tanggal), Tanggal: D.tglIndo(ujian.tanggal),
          JamAwal: fJamMulai.value, JamAkhir: fJamSelesai.value, Ruang: fRuang.value, Metode: fMetode.value, Penulisan: fTulis.value, Saran: fSaran.value },
        skor: (p) => D.f2(pgBy[p] && pgBy[p].nilai), nama: (p) => pgBy[p] ? pgBy[p].nama_gelar : "",
      };
    }

    async function unduhBA() {
      await muatNilai(true);                     // BA memakai nilai terbaru, tanpa memuat ulang halaman
      const { D, hasilLabel, umum, skor, nama } = dataBA();
      try {
        if (JENIS === "skripsi") {
          const base = { ...umum, Hasil: hasilLabel, Skor_Pembimbing: skor("ketua"), Skor_Penguji1: skor("penguji1"), Skor_Penguji2: skor("penguji2"),
            NamaPembimbing: nama("ketua"), NamaPenguji1: nama("penguji1"), NamaPenguji2: nama("penguji2") };
          if (kartu.tahap === "proposal") {
            return await D.buat("1_Form BA Proposal Skripsi.docx", { ...base, JudulProposalSkripsi: kartu.judul || "", JudulProposalSkripsiRevisi: fJudul.value, Rata: D.f2(nu.nilai_ujian) },
              `BA Seminar Proposal Skripsi - ${kartu.nama}`);
          }
          const jt = PERAN_URUT.every((p) => pgBy[p] && pgBy[p].nilai !== null && pgBy[p].nilai !== undefined)
            ? 2 * pgBy.ketua.nilai + Number(pgBy.penguji1.nilai) + Number(pgBy.penguji2.nilai) : "";
          return await D.buat("2_Form BA Ujian Skripsi.docx", { ...base, JudulSkripsi: kartu.judul || "", JudulSkripsiRevisi: fJudul.value, JumlahTotal: D.f2(jt),
            Rerata: D.f2(nu.nilai_ujian), TanggalRevisi: D.tambahBulan(ujian.tanggal, 1) }, `BA Seminar Akhir Skripsi - ${kartu.nama}`);
        }
        // tesis: P1 = Ketua Tim Penguji, P2 = Anggota, P3 = Pembimbing (bobot 0,25 / 0,25 / 0,50)
        const base = { ...umum, Skor_KetuaSidang: skor("ketua"), Skor_Penguji1: skor("penguji1"), Skor_Penguji2: skor("penguji2"),
          NamaKetuaSidang: nama("ketua"), NamaPenguji1: nama("penguji1"), NamaPenguji2: nama("penguji2"), Rata: D.f2(nu.nilai_ujian) };
        if (kartu.tahap === "proposal") {
          return await D.buat("tesis/2_BA_Proposal_Tesis.docx", { ...base, Hasil: hasilLabel, JudulProposalTesis: kartu.judul || "", JudulProposalTesisRevisi: fJudul.value },
            `BA Seminar Proposal Tesis - ${kartu.nama}`);
        }
        if (kartu.tahap === "akhir") {
          return await D.buat("tesis/2_BA_Seminar_Tesis.docx", { ...base, Hasil: hasilLabel, NamaPembimbing: kartu.pembimbing || "", JudulTesis: kartu.judul || "",
            JudulTesisRevisi: fJudul.value, TanggalRevisi: D.tambahBulan(ujian.tanggal, 1) }, `BA Seminar Tesis - ${kartu.nama}`);
        }
        return await D.buat("tesis/2_BA_Publikasi_Tesis.docx", { ...base, JudulTesis: kartu.judul || "" }, `BA Penilaian Naskah Publikasi - ${kartu.nama}`);
      } catch (e) { toast("Gagal membuat dokumen: " + pesanError(e), "bad"); }
    }

    async function unduhNilaiAkhir() {
      const D = window.SipintasDokumen;
      try {
        const r = (await q(SP().from("v_rekap").select("*").eq("tugas_akhir_id", kartu.tugas_akhir_id)))[0];
        const tahapTeks = J.tahap.map((t) => TAHAP[t].toLowerCase()).join(", ");
        if (!r || r.nilai_ta === null) { toast(`Nilai akhir belum lengkap (${tahapTeks} harus final).`, "bad"); return; }
        const nama = (p) => pgBy[p] ? pgBy[p].nama_gelar : "";
        if (JENIS === "skripsi") {
          return await D.buat("3_Form Nilai Akhir Skripsi.docx", {
            Nama: kartu.nama, NIM: kartu.nim, Pembimbing: kartu.pembimbing || "", JudulSkripsi: kartu.judul || "",
            Skor_Proposal: D.f2(r.nilai_proposal), Skor_Seminar: D.f2(r.nilai_akhir), Rata: D.f2(r.nilai_ta), NilaiHuruf: r.huruf || "",
            NamaPembimbing: nama("ketua"), NamaPenguji1: nama("penguji1"), NamaPenguji2: nama("penguji2"), Tanggal: D.tglIndo(new Date()),
          }, `Nilai Akhir Skripsi - ${kartu.nama}`);
        }
        return await D.buat("tesis/3_Form_Nilai_Akhir_Tesis.docx", {
          Nama: kartu.nama, NIM: kartu.nim, Pembimbing: kartu.pembimbing || "", JudulTesis: r.judul_akhir || kartu.judul || "",
          Skor_Proposal: D.f2(r.nilai_proposal), Skor_Seminar: D.f2(r.nilai_akhir), Skor_Publikasi: D.f2(r.nilai_publikasi),
          Rata: D.f2(r.nilai_ta), NilaiHuruf: r.huruf || "", Tanggal: D.tglIndo(new Date()),
          NamaKetuaSidang: nama("ketua"), NamaPenguji1: nama("penguji1"), NamaPenguji2: nama("penguji2"),
        }, `Nilai Akhir Tesis - ${kartu.nama}`);
      } catch (e) { toast("Gagal membuat dokumen: " + pesanError(e), "bad"); }
    }

    const buatTabelNilai = () => h("div", { class: "table-wrap" }, h("table", { class: "data" },
      h("thead", null, h("tr", null, h("th", { text: "Peran" }), h("th", { text: "Penguji" }), h("th", { text: "Status" }), h("th", { class: "num", text: "Nilai" }))),
      h("tbody", null, PERAN_URUT.map((p) => {
        const x = pgBy[p];
        const s = statusNilai(x);
        return h("tr", null, h("td", { text: PERAN[p] }), h("td", { text: x ? x.nama_gelar : "—" }),
          h("td", null, h("span", { class: "badge " + s[1], text: s[0] })), h("td", { class: "num", text: x && (x.dikunci || x.terkirim) ? f2(x.nilai) : "—" }));
      })),
      h("tfoot", null, h("tr", null, h("td", { colspan: 3, style: { fontWeight: 700 }, text: `Nilai ${TAHAP[kartu.tahap]} = ${J.rumus}` }),
        h("td", { class: "num", style: { fontSize: "18px" }, text: f2(nu.nilai_ujian) })))));
    const musAktif = await musyawarahAktif(kartu.tahap);
    const buatInfoNilai = () => nu.nilai_ujian === null || nu.nilai_ujian === undefined
      ? [h("div", { class: "notice warn", text: musAktif
        ? `Baru ${Object.values(pgBy).filter((x) => x.terkirim).length} dari 3 penguji mengirim nilai. Nilai ujian muncul setelah ketiga nilai disepakati lewat pernyataan Ketua Tim Penguji (tombol “Bacakan pernyataan nilai”) dan dikunci — klik “Muat ulang nilai” untuk memperbarui tanpa kehilangan catatan.`
        : `Baru ${nu.jumlah_final || 0} dari 3 penguji mengirim nilai final. Nilai ujian muncul setelah semua penguji mengirim — klik “Muat ulang nilai” untuk memperbarui tanpa kehilangan catatan.` })] : [];
    const wadahTabel = h("div", null, buatTabelNilai());
    const wadahInfo = h("div", null, ...buatInfoNilai());
    const totalBA = h("b", { text: f2(nu.nilai_ujian) });
    const infoMuat = h("span", { class: "muted small" });
    const btnMuat = h("button", { class: "btn btn-outline btn-sm", type: "button", text: "↻ Muat ulang nilai",
      title: "Ambil nilai terbaru dari penguji tanpa memuat ulang halaman (catatan tidak hilang)", on: { click: () => muatNilai(false) } });
    async function muatNilai(diam) {
      btnMuat.disabled = true;
      try {
        const [pg2, nv2] = await Promise.all([
          q(SP().from("v_penguji").select("*").eq("ujian_id", ujianId)),
          q(SP().from("v_nilai_ujian").select("*").eq("ujian_id", ujianId)),
        ]);
        pgBy = Object.fromEntries(pg2.map((p) => [p.peran, p])); nu = nv2[0] || {};
        wadahTabel.replaceChildren(buatTabelNilai());
        wadahInfo.replaceChildren(...buatInfoNilai());
        totalBA.textContent = f2(nu.nilai_ujian);
        infoMuat.textContent = `Diperbarui ${new Date().toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit", second: "2-digit" })}`;
        if (!diam) toast(`Nilai dimuat ulang (${nu.jumlah_final || 0} dari 3 final).`, "ok");
      } catch (e) { if (!diam) toast(pesanError(e), "bad"); }
      finally { btnMuat.disabled = false; }
    }

    const tampilkanNA = JENIS === "skripsi" ? kartu.tahap === "akhir" : kartu.tahap !== "proposal";
    tampil(
      kembali(isAdmin && !ketua ? R(`/admin/ta/${kartu.tugas_akhir_id}`) : R(), "Kembali"),
      kepala(`Berita Acara · ${labelTahap(kartu)}`, kartu.nama, `${kartu.nim} · ${tgl(ujian.tanggal)}`,
        !bisaUbah ? h("span", { class: "badge dim", text: ujian.dikunci ? "Ujian dikunci" : "Hanya baca" }) : null),
      wadahInfo,
      kartu.tahap === "publikasi" ? h("div", { class: "notice info", text: duaNaskah(kartu)
        ? `Magister by Research: ${labelTahap(kartu)} dari dua naskah. Jadwal dan tim penguji dibuat mengikuti seminar tesis; admin dapat mengubahnya terpisah.`
        : "Jadwal dan tim penguji naskah publikasi mengikuti seminar tesis." }) : null,
      bisaUbah && J.tutupOtomatis && adaHasil ? h("div", { class: "notice info", text: "Isi hasil berita acara setelah musyawarah. Bila semua nilai sudah masuk dan hasil BA terisi, ujian otomatis Selesai & dikunci 24 jam setelah nilai terakhir masuk (kecuali admin menutupnya lebih dulu); setelah itu BA tidak bisa diubah." }) : null,
      h("div", { class: "grid grid-cols-2" },
        h("div", { class: "card" },
          h("div", { class: "card-head" }, h("h2", { text: "Nilai penguji" }), h("div", { class: "muat-nilai" }, infoMuat, btnMuat,
            musAktif && ketua ? h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Bacakan pernyataan nilai",
              on: { click: () => bukaPernyataan(ujianId, { setelah: () => muatNilai(true) }) } }) : null)),
          wadahTabel,
          h("p", { class: "muted small", style: { marginTop: "10px" } }, "Judul: ", kartu.judul || "—")),
        h("div", { class: "card" }, h("h2", { text: "Pelaksanaan" }),
          h("div", { class: "form-grid" },
            h("div", { class: "field" }, h("label", { text: "Jam mulai" }), fJamMulai),
            h("div", { class: "field" }, h("label", { text: "Jam selesai" }), fJamSelesai),
            h("div", { class: "field span-all" }, h("label", { text: "Ruang" }), fRuang, daftarRuang),
            adaHasil ? h("div", { class: "field span-all" }, h("span", { class: "label", text: "Hasil " + TAHAP[kartu.tahap].toLowerCase() }), hasil) : null))),
      adaRevisi ? h("div", { class: "card" },
        h("div", { class: "card-head" }, h("h2", { text: "Catatan revisi" }), bisaUbah ? infoCatatan : null),
        h("div", { class: "form-grid" },
          h("div", { class: "field span-all" }, h("label", { text: "Judul (usulan revisi)" }), fJudul),
          h("div", { class: "field span-all" }, h("label", { text: "Metode penelitian" }), fMetode),
          h("div", { class: "field span-all" }, h("label", { text: "Teknik penulisan" }), fTulis),
          h("div", { class: "field span-all" }, h("label", { text: "Saran-saran lain" }), fSaran))) : null,
      h("div", { class: "scorebar" },
        h("span", { class: "total" }, "Nilai ujian:", totalBA),
        h("div", { class: "actions" },
          tombolEndorse(kartu, false),
          tampilkanNA ? h("button", { class: "btn btn-outline", type: "button", text: "Form nilai akhir (.docx)", on: { click: unduhNilaiAkhir } }) : null,
          h("button", { class: "btn btn-outline", type: "button", text: "Unduh berita acara (.docx)", on: { click: unduhBA } }),
          bisaUbah ? h("button", { class: "btn btn-primary", type: "button", text: "Simpan", on: { click: simpan } }) : null)));
  }

  /* ================================================================ BERITA ACARA — DISERTASI */
  const lamaUjian = (a, b) => {
    if (!a || !b) return "";
    const m = (t) => { const [x, y] = String(t).split(":").map(Number); return x * 60 + y; };
    const d = m(b) - m(a);
    return d > 0 ? `${Math.floor(d / 60)} jam ${d % 60} menit` : "";
  };
  function opsiJamBA(val, aktif) {
    const s = h("select", { class: "input", disabled: !aktif });
    s.append(h("option", { value: "", text: "—" }));
    for (let m = 7 * 60; m <= 20 * 60; m += 30) {
      const t = `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
      s.append(h("option", { value: t, text: t + " WIB", selected: jam(val) === t }));
    }
    return s;
  }

  async function viewBADisertasi(ujianId) {
    memuat();
    const kartu = (await q(SP().from("v_kartu_ujian").select("*").eq("ujian_id", ujianId)))[0];
    if (!kartu || kartu.jenis !== JENIS) return halamanError("Ujian tidak ditemukan", "Ujian ini tidak ada atau Anda tidak memiliki akses.");
    const penulis = !!kartu.penulis_ba_saya;
    if (!penulis && !isPantau) return halamanError("Tidak diizinkan", "Berita acara hanya untuk ketua sidang / ketua tim penilai, admin, dan pemantau.");
    const kelayakan = kartu.tahap === "kelayakan";
    const [ujian, penguji, nilai, rapat, ta] = await Promise.all([
      q(SP().from("ujian").select("*").eq("id", ujianId).single()),
      q(SP().from("v_penguji").select("*").eq("ujian_id", ujianId)),
      q(SP().from("v_nilai_ujian").select("*").eq("ujian_id", ujianId)),
      kelayakan ? q(SP().from("rapat").select("*").eq("ujian_id", ujianId)) : Promise.resolve([]),
      q(SP().from("v_ta").select("judul_proposal,judul_akhir,pembimbing,pembimbing2,pembimbing3").eq("id", kartu.tugas_akhir_id)),
    ]);
    const t = ta[0] || {};
    const nu = nilai[0] || {};
    const bisaUbah = (penulis || isAdmin) && !ujian.dikunci;
    const pgBy = Object.fromEntries(penguji.map((p) => [p.peran, p]));
    const daftarPeran = peranTahap(kartu.tahap).filter((x) => pgBy[x.peran] || x.wajib);
    const nama = (p) => pgBy[p] ? pgBy[p].nama_gelar : "";
    const judulDis = t.judul_akhir || t.judul_proposal || "";
    const kembaliKe = isAdmin && !penulis ? R(`/admin/ta/${kartu.tugas_akhir_id}`) : R();
    const D = window.SipintasDokumen;

    // --- nilai penilai
    const tabelNilai = h("div", { class: "table-wrap" }, h("table", { class: "data" },
      h("thead", null, h("tr", null, h("th", { text: "Peran" }), h("th", { text: "Penilai" }), h("th", { text: "Status" }), h("th", { class: "num", text: "Nilai" }))),
      h("tbody", null, daftarPeran.map((x) => {
        const p = pgBy[x.peran];
        const s = !p ? ["Belum ditetapkan", "dim"] : p.dikunci ? ["Final", "ok"] : p.penilaian_id ? ["Draf", "warn"] : ["Belum dinilai", "bad"];
        return h("tr", null, h("td", { text: x.label }), h("td", null, p ? p.nama_gelar : "—", p && p.tamu ? h("span", { class: "badge dim", text: "eksternal" }) : null),
          h("td", null, h("span", { class: "badge " + s[1], text: s[0] })), h("td", { class: "num", text: p && p.dikunci ? f2(p.nilai) : "—" }));
      })),
      h("tfoot", null, h("tr", null, h("td", { colspan: 3, style: { fontWeight: 700 }, text: `Nilai ${labelTahap(kartu)} = ${J.rumus}` }),
        h("td", { class: "num", style: { fontSize: "18px" }, text: f2(nu.nilai_ujian) })))));

    // --- komentar penilai
    const adaKomentar = penguji.filter((p) => p.komentar || p.saran || p.alasan_penolakan || p.rekomendasi_hasil);
    const kartuKomentar = adaKomentar.length ? h("div", { class: "card" }, h("h2", { text: "Komentar & saran penilai" }),
      adaKomentar.sort((a, b) => (a.urutan_peran || 0) - (b.urutan_peran || 0)).map((p) => h("div", { style: { marginBottom: "12px" } },
        h("div", { class: "note-label", text: `${p.label_peran || PERAN[p.peran]} — ${p.nama_gelar}${p.rekomendasi_hasil ? " · rekomendasi: " + labelHasil(kartu.tahap, p.rekomendasi_hasil) : ""}` }),
        h("div", { class: "note-box", text: [p.komentar && "Komentar: " + p.komentar, p.saran && "Saran: " + p.saran,
          p.alasan_penolakan && "Alasan penolakan: " + p.alasan_penolakan].filter(Boolean).join("\n\n") || "—" })))) : null;

    // --- pelaksanaan (ujian biasa) atau rapat (kelayakan)
    let blokPelaksanaan, tombol = [];
    if (!kelayakan) {
      const fMulai = opsiJamBA(ujian.jam_mulai, bisaUbah), fSelesai = opsiJamBA(ujian.jam_selesai, bisaUbah);
      const fRuang = h("input", { class: "input", list: "daftarRuang", value: ujian.ruang || "", readOnly: !bisaUbah, placeholder: "Pilih / ketik ruang" });
      const opsi = hasilList(kartu.tahap);
      const fHasil = opsi.length
        ? h("div", { class: "radio-row", role: "radiogroup", "aria-label": "Hasil" }, opsi.map(([v, l]) => h("label", null,
            h("input", { type: "radio", name: "hasil", value: v, checked: ujian.hasil === v, disabled: !bisaUbah }), h("span", { text: l }))))
        : h("textarea", { class: "input", rows: 2, readOnly: !bisaUbah, value: ujian.hasil_teks || "", placeholder: "Hasil seminar" });
      const fCat = h("textarea", { class: "input", rows: 4, readOnly: !bisaUbah, value: ujian.catatan_ba || "", placeholder: "Catatan lain untuk berita acara" });
      const hasilDipilih = () => { const x = $("input[name=hasil]:checked"); return x ? x.value : null; };
      blokPelaksanaan = h("div", { class: "card" }, h("h2", { text: "Pelaksanaan" }),
        h("div", { class: "form-grid" },
          h("div", { class: "field" }, h("label", { text: "Jam mulai" }), fMulai),
          h("div", { class: "field" }, h("label", { text: "Jam selesai" }), fSelesai),
          h("div", { class: "field span-all" }, h("label", { text: "Ruang" }), fRuang, h("datalist", { id: "daftarRuang" }, RUANG.map((r) => h("option", { value: r })))),
          h("div", { class: "field span-all" }, h("span", { class: "label", text: "Hasil " + TAHAP[kartu.tahap].toLowerCase() }), fHasil),
          h("div", { class: "field span-all" }, h("label", { text: "Catatan lain" }), fCat)));
      const simpan = async () => {
        try {
          await q(SP().rpc("simpan_berita_acara", { p_ujian_id: ujianId, p_jam_mulai: fMulai.value || null, p_jam_selesai: fSelesai.value || null,
            p_ruang: fRuang.value.trim() || null, p_hasil: opsi.length ? hasilDipilih() : null,
            p_hasil_teks: opsi.length ? null : fHasil.value.trim() || null, p_catatan_ba: fCat.value.trim() || null }));
          toast("Berita acara tersimpan.", "ok");
        } catch (e) { toast(pesanError(e), "bad"); }
      };
      const unduh = async () => {
        try {
          const data = { Hari: D.hariIndo(ujian.tanggal), Tanggal: D.tglIndo(ujian.tanggal), Nama: kartu.nama, NIM: kartu.nim,
            JudulProposal: t.judul_proposal || "", JudulDisertasi: judulDis, JamAwal: fMulai.value, JamAkhir: fSelesai.value,
            Lama: lamaUjian(fMulai.value, fSelesai.value), HasilUjian: opsi.length ? labelHasil(kartu.tahap, hasilDipilih()) : fHasil.value,
            Catatan: fCat.value, ketuaSidang: nama("ketua") };
          ["promotor", "kopromotor1", "kopromotor2", "pembahas1", "pembahas2", "eksternal1", "eksternal2"].forEach((p) => { data[p] = nama(p); });
          await D.buat("disertasi/" + J.formBA[kartu.tahap], data, `BA ${TAHAP[kartu.tahap]} - ${kartu.nama}`);
        } catch (e) { toast("Gagal membuat dokumen: " + pesanError(e), "bad"); }
      };
      tombol = [h("button", { class: "btn btn-outline", type: "button", text: "Unduh berita acara (.docx)", on: { click: unduh } }),
        bisaUbah ? h("button", { class: "btn btn-primary", type: "button", text: "Simpan", on: { click: simpan } }) : null];
    } else {
      const rp = Object.fromEntries(rapat.map((r) => [r.jenis, r]));
      blokPelaksanaan = ["pendahuluan", "pleno"].map((jr) => {
        const r = rp[jr] || {};
        const fTgl = h("input", { class: "input", type: "date", value: r.tanggal || (jr === "pleno" ? ujian.tanggal || "" : ""), readOnly: !bisaUbah });
        const fMulai = opsiJamBA(r.jam_mulai, bisaUbah), fSelesai = opsiJamBA(r.jam_selesai, bisaUbah);
        const fRuang = h("input", { class: "input", list: "daftarRuang-" + jr, value: r.ruang || "", readOnly: !bisaUbah, placeholder: "Pilih / ketik ruang" });
        const fHasil = h("textarea", { class: "input", rows: 2, readOnly: !bisaUbah, value: r.hasil || "", placeholder: `Hasil rapat ${jr}` });
        const fCat = h("textarea", { class: "input", rows: 3, readOnly: !bisaUbah, value: r.catatan || "", placeholder: "Catatan lain" });
        const judul = jr === "pendahuluan" ? "Rapat Pendahuluan Tim Penilai" : "Rapat Pleno Tim Penilai";
        const simpan = async () => {
          try {
            await q(SP().rpc("simpan_rapat", { p_ujian_id: ujianId, p_jenis: jr, p_tanggal: fTgl.value || null, p_jam_mulai: fMulai.value || null,
              p_jam_selesai: fSelesai.value || null, p_ruang: fRuang.value.trim() || null, p_hasil: fHasil.value.trim() || null, p_catatan: fCat.value.trim() || null }));
            toast(`BA ${judul.toLowerCase()} tersimpan.`, "ok");
          } catch (e) { toast(pesanError(e), "bad"); }
        };
        const unduh = async () => {
          try {
            await D.buat("disertasi/" + J.formBA[jr], {
              Hari: D.hariIndo(fTgl.value), Tanggal: D.tglIndo(fTgl.value), Nama: kartu.nama, NIM: kartu.nim, JudulDisertasi: judulDis,
              JamAwal: fMulai.value, JamAkhir: fSelesai.value, Lama: lamaUjian(fMulai.value, fSelesai.value), HasilUjian: fHasil.value, Catatan: fCat.value,
              Promotor: t.pembimbing || "", Kopromotor1: t.pembimbing2 || "", Kopromotor2: t.pembimbing3 || "",
              KetuaPenilai: nama("ketua"), Penilai1: nama("penguji1"), Penilai2: nama("penguji2") }, `BA ${judul} - ${kartu.nama}`);
          } catch (e) { toast("Gagal membuat dokumen: " + pesanError(e), "bad"); }
        };
        return h("div", { class: "card" },
          h("div", { class: "split" }, h("h2", { text: judul }), r.updated_at ? h("span", { class: "badge ok", text: "tersimpan" }) : h("span", { class: "badge dim", text: "belum diisi" })),
          h("div", { class: "form-grid" },
            h("div", { class: "field" }, h("label", { text: "Tanggal" }), fTgl),
            h("div", { class: "field" }, h("label", { text: "Ruang" }), fRuang, h("datalist", { id: "daftarRuang-" + jr }, RUANG.map((x) => h("option", { value: x })))),
            h("div", { class: "field" }, h("label", { text: "Jam mulai" }), fMulai),
            h("div", { class: "field" }, h("label", { text: "Jam selesai" }), fSelesai),
            h("div", { class: "field span-all" }, h("label", { text: "Hasil rapat" }), fHasil),
            h("div", { class: "field span-all" }, h("label", { text: "Catatan lain" }), fCat)),
          h("div", { class: "actions end", style: { marginTop: "12px" } },
            h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh BA (.docx)", on: { click: unduh } }),
            bisaUbah ? h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Simpan BA rapat", on: { click: simpan } }) : null));
      });
    }

    tampil(
      kembali(kembaliKe, "Kembali"),
      kepala(`Berita Acara · ${labelTahap(kartu)}`, kartu.nama, `${kartu.nim} · ${tgl(ujian.tanggal)}`,
        !bisaUbah ? h("span", { class: "badge dim", text: ujian.dikunci ? "Ujian dikunci" : "Hanya baca" }) : null),
      nu.nilai_ujian === null || nu.nilai_ujian === undefined
        ? h("div", { class: "notice warn", text: `Baru ${nu.jumlah_final || 0} dari ${penguji.length} penilai mengirim nilai final. Nilai muncul setelah semua penilai mengirim.` }) : null,
      kelayakan ? h("div", { class: "notice info", text: "Ujian Kelayakan: isi BA Rapat Pendahuluan dan Rapat Pleno Tim Penilai. Penilaian publikasi dilakukan per naskah (menu Penilaian Saya → Publikasi)." }) : null,
      h("div", { class: "grid grid-cols-2" },
        h("div", { class: "card" }, h("h2", { text: "Nilai penilai" }), tabelNilai,
          h("p", { class: "muted small", style: { marginTop: "10px" } }, "Judul: ", kartu.judul || "—")),
        kelayakan ? kartuKomentar || h("div", { class: "card" }, h("h2", { text: "Tim promotor" }),
          h("dl", { class: "kv" }, J.labelPb.map((l, i) => [h("dt", { text: l }), h("dd", { text: [t.pembimbing, t.pembimbing2, t.pembimbing3][i] || "—" })])))
          : blokPelaksanaan),
      kelayakan ? blokPelaksanaan : kartuKomentar,
      h("div", { class: "scorebar" },
        h("span", { class: "total" }, `Nilai ${labelTahap(kartu)}:`, h("b", { text: f2(nu.nilai_ujian) })),
        h("div", { class: "actions" }, tombol)));
  }

  /* ================================================================ REKAP */
  const URUT_REKAP = {
    sidang_desc: "Tanggal sidang terbaru", sidang_asc: "Tanggal sidang terlama",
    nama_asc: "Nama A–Z", nilai_desc: "Nilai akhir tertinggi",
  };
  async function viewRekap() {
    const saya = !isPantau && isDosen && REKAP_DOSEN.includes(JENIS);   // dosen biasa: hanya mahasiswa yang dibimbing/diuji
    if (!isPantau && !saya) return halamanError("Tidak diizinkan", `Rekap nilai hanya untuk admin dan pemantau ${J.kecil}.`);
    if (JENIS === "disertasi") return viewRekapDisertasi();
    memuat();
    const fr = st(saya ? "rekap_saya" : "rekap", { cari: "", status: "", lengkap: "", urut: "sidang_desc", page: 1, size: 20 });
    let data;
    if (saya) {
      const [rows, dosen] = await Promise.all([q(SP().rpc("rekap_saya", { p_jenis: JENIS })), dosenList()]);
      const namaPendek = Object.fromEntries(dosen.map((d) => [d.orang_id, d.nama]));
      data = rows.map((r) => ({ ...r, pembimbing_pendek: namaPendek[r.pembimbing_id] || r.pembimbing }));
    } else {
      const [rekap, ta, dosen] = await Promise.all([
        q(SP().from("v_rekap").select("*").eq("jenis", JENIS)),
        q(SP().from("v_ta").select("id,pembimbing,pembimbing_id,proposal_tanggal,akhir_tanggal,angkatan").eq("jenis", JENIS)),
        dosenList(),
      ]);
      const namaPendek = Object.fromEntries(dosen.map((d) => [d.orang_id, d.nama]));
      const taBy = Object.fromEntries(ta.map((t) => [t.id, { ...t, pembimbing_pendek: namaPendek[t.pembimbing_id] || t.pembimbing }]));
      data = rekap.map((r) => ({ ...r, ...(taBy[r.tugas_akhir_id] || {}) }));
    }
    const labelPeranSaya = (r) => String(r.peran_saya || "").split(",").filter(Boolean)
      .map((x) => x === "pembimbing" ? "Pembimbing" : (J.PERAN_PENDEK[x] || PERAN[x] || x)).filter((v, i, a) => a.indexOf(v) === i).join(", ");

    const tbody = h("tbody"), pagerBox = h("div");
    const info = h("span", { class: "muted small" });
    const thSidang = h("th", { class: "sortable nowrap", tabindex: 0, title: "Urutkan berdasarkan tanggal sidang",
      on: { click: () => ubahUrut(fr.urut === "sidang_desc" ? "sidang_asc" : "sidang_desc"),
            keydown: (e) => e.key === "Enter" && ubahUrut(fr.urut === "sidang_desc" ? "sidang_asc" : "sidang_desc") } });
    const pilihUrut = h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => ubahUrut(e.target.value) } },
      Object.entries(URUT_REKAP).map(([k, v]) => h("option", { value: k, text: "Urut: " + v, selected: fr.urut === k })));
    function ubahUrut(u) { fr.urut = u; fr.page = 1; pilihUrut.value = u; isiTabel(); }

    function saring() {
      const c = fr.cari.toLowerCase();
      let rows = data.filter((r) => (!c || [r.nama, r.nim, r.pembimbing, r.judul_akhir, r.judul_proposal, tgl(r.akhir_tanggal)].some((x) => String(x || "").toLowerCase().includes(c)))
        && (!fr.status || r.status === fr.status)
        && (!fr.lengkap || (fr.lengkap === "ya" ? r.nilai_ta !== null : r.nilai_ta === null)));
      const u = fr.urut;
      if (u === "sidang_desc" || u === "sidang_asc") rows = urutTanggal(rows, "akhir_tanggal", u === "sidang_desc");
      else if (u === "nama_asc") rows.sort((a, b) => String(a.nama).localeCompare(String(b.nama), "id"));
      else if (u === "nilai_desc") rows.sort((a, b) => (b.nilai_ta ?? -1) - (a.nilai_ta ?? -1));
      return rows;
    }
    function isiTabel() {
      const rows = saring();
      thSidang.replaceChildren("Tanggal Sidang", h("span", { class: "arrow", text: fr.urut === "sidang_desc" ? "▼" : fr.urut === "sidang_asc" ? "▲" : "↕" }));
      info.textContent = `${rows.length} dari ${data.length} mahasiswa`;
      const awal = (fr.page - 1) * fr.size;
      tbody.replaceChildren(...potong(rows, fr).map((r, i) => h("tr", { class: "click", tabindex: 0, on: { click: () => detailRekap(r), keydown: (e) => e.key === "Enter" && detailRekap(r) } },
        h("td", { class: "muted", text: awal + i + 1 }), h("td", { class: "nowrap", text: r.nim }), h("td", null, r.nama, lencanaMBR(r) ? " " : null, lencanaMBR(r)),
        h("td", { class: "small", title: r.pembimbing || "", text: r.pembimbing_pendek || "—" }),
        saya ? h("td", { class: "small", text: labelPeranSaya(r) }) : null,
        h("td", { class: "nowrap", text: tgl(r.akhir_tanggal) }), h("td", null, badgeStatusTA(r.status)),
        J.tahap.map((t) => t === "publikasi" && duaNaskah(r)
          ? h("td", { class: "num", title: `Naskah Publikasi 1: ${f2(r.nilai_publikasi1)} · Naskah Publikasi 2: ${f2(r.nilai_publikasi2)} (dirata-rata)` },
            h("div", { text: f2(r[NILAI_TAHAP[t]]) }), h("div", { class: "muted small nowrap", text: `${f2(r.nilai_publikasi1)} | ${f2(r.nilai_publikasi2)}` }))
          : h("td", { class: "num", text: f2(r[NILAI_TAHAP[t]]) })),
        h("td", { class: "num", text: r.nilai_ta === null ? "—" : f2(r.nilai_ta) }),
        h("td", null, r.huruf ? h("span", { class: "badge ok", text: r.huruf }) : h("span", { class: "badge dim", text: "Belum lengkap" })))));
      pagerBox.replaceChildren(pager(rows.length, fr, isiTabel));
    }
    function csv() {
      const rows = saring();
      const mbrKol = !!J.programMBR;      // tesis: kolom program + nilai naskah publikasi 1 & 2
      const head = ["NIM", "Nama", "Pembimbing", "Status", ...(mbrKol ? ["Program", "Jumlah naskah publikasi"] : []), "Tgl Seminar Proposal", "Tgl Sidang (" + TAHAP.akhir + ")",
        ...J.tahap.map((t) => `Nilai ${TAHAP[t]}`), ...(mbrKol ? [`Nilai ${TAHAP.publikasi} 1`, `Nilai ${TAHAP.publikasi} 2`] : []), "Nilai Akhir", "Huruf", "Judul"];
      const esc = (v) => `"${String(v ?? "").replace(/"/g, '""')}"`;
      const n = (v) => v === null || v === undefined ? "" : Number(v).toFixed(2);
      const lines = [head.map(esc).join(",")].concat(rows.map((r) => [r.nim, r.nama, r.pembimbing, STATUS_TA[r.status],
        ...(mbrKol ? [r.program === "mbr" ? "MBR" : "Reguler", r.jumlah_naskah || 1] : []), r.proposal_tanggal, r.akhir_tanggal,
        ...J.tahap.map((t) => n(r[NILAI_TAHAP[t]])), ...(mbrKol ? [n(r.nilai_publikasi1), duaNaskah(r) ? n(r.nilai_publikasi2) : ""] : []),
        r.nilai_ta ?? "", r.huruf ?? "", r.judul_akhir || r.judul_proposal].map(esc).join(",")));
      const blob = new Blob(["﻿" + lines.join("\r\n")], { type: "text/csv;charset=utf-8" });
      const a = h("a", { href: URL.createObjectURL(blob), download: `Rekap Nilai ${J.nama} ${tglLokal()}.csv` });
      document.body.append(a); a.click(); a.remove();
    }
    const reset = () => { fr.page = 1; isiTabel(); };
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, pembimbing, judul, tanggal…", value: fr.cari, on: { input: (e) => { fr.cari = e.target.value; reset(); } } });
    const status = h("select", { class: "input", on: { change: (e) => { fr.status = e.target.value; reset(); } } },
      h("option", { value: "", text: "Semua status" }), Object.entries(STATUS_TA).map(([k, v]) => h("option", { value: k, text: v, selected: fr.status === k })));
    const lengkap = h("select", { class: "input", on: { change: (e) => { fr.lengkap = e.target.value; reset(); } } },
      [["", "Semua nilai"], ["ya", "Nilai lengkap"], ["tidak", "Belum lengkap"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.lengkap === k })));

    const huruf = {};
    data.forEach((r) => { if (r.huruf) huruf[r.huruf] = (huruf[r.huruf] || 0) + 1; });
    tampil(
      kepala(`${J.nama} · Rekapitulasi`, saya ? `Rekap Nilai ${J.nama} — Mahasiswa Saya` : `Rekap Nilai ${J.nama}`,
        saya ? "Hanya mahasiswa yang Anda bimbing atau uji. Nilai akhir muncul setelah semua penilai mengirim nilai final."
          : lvl === "pemantau" ? "Mode pemantau: hanya melihat. Klik baris untuk rincian." : "Klik baris untuk melihat rincian nilai dan unduh dokumen.",
        h("button", { class: "btn btn-outline", type: "button", text: "Unduh CSV", on: { click: csv } })),
      JENIS === "tesis" ? h("p", { class: "muted small", style: { marginBottom: "12px" },
        text: "Nilai akhir tesis = (2 × Proposal + 5 × Seminar Tesis + 1 × Naskah Publikasi) / 8; muncul bila semua komponen final. "
          + "Magister by Research (MBR): jalur 1 jurnal internasional bereputasi = satu naskah; jalur 2 prosiding konferensi internasional bereputasi = rata-rata Naskah Publikasi 1 & 2 (keduanya harus final)." }) : null,
      h("div", { class: "stats" },
        h("div", { class: "stat" }, h("b", { text: data.length }), h("span", { text: "Mahasiswa" })),
        h("div", { class: "stat" }, h("b", { text: data.filter((r) => r.nilai_ta !== null).length }), h("span", { text: "Nilai akhir lengkap" })),
        Object.entries(huruf).sort().map(([k, n]) => h("div", { class: "stat" }, h("b", { text: n }), h("span", { text: "Huruf " + k })))),
      h("div", { class: "toolbar" }, cari, status, lengkap, pilihUrut, info),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, h("th", { text: "#" }), h("th", { text: "NIM" }), h("th", { text: "Nama" }), h("th", { text: "Pembimbing" }),
          saya ? h("th", { text: "Peran saya" }) : null, thSidang,
          h("th", { text: "Status" }), J.tahap.map((t) => h("th", { class: "num", text: t === "proposal" ? "Proposal" : TAHAP[t] })),
          h("th", { class: "num", text: "Nilai Akhir" }), h("th", { text: "Huruf" }))),
        tbody)),
      pagerBox);
    isiTabel();
  }

  async function detailRekap(r) {
    const dlg = $("#dialog");
    dlg.replaceChildren(h("div", { class: "dlg-body" }, h("span", { class: "spinner" })));
    dlg.showModal();
    try {
      // Admin/pemantau membaca view langsung; dosen biasa lewat RPC (angka rerata saja, tanpa PI/butir)
      const [nilai, pi] = isPantau ? await Promise.all([
        q(SP().from("v_nilai_ujian").select("*").eq("tugas_akhir_id", r.tugas_akhir_id)),
        q(SP().from("v_pi").select("pi,rata").eq("tugas_akhir_id", r.tugas_akhir_id).order("pi")),
      ]) : [await q(SP().rpc("rincian_nilai", { p_tugas_akhir_id: r.tugas_akhir_id })), []];
      nilai.sort((a, b) => J.tahap.indexOf(a.tahap) - J.tahap.indexOf(b.tahap) || (a.ke || 1) - (b.ke || 1) || a.percobaan - b.percobaan);
      dlg.replaceChildren(
        h("div", { class: "dlg-body" },
          h("h2", { text: r.nama }), h("p", { class: "muted", text: `${r.nim} · ${r.pembimbing || ""}${J.programMBR && r.program === "mbr" ? " · " + LABEL_PROGRAM.mbr + " (" + LABEL_JALUR_MBR[duaNaskah(r) ? 2 : 1] + ")" : ""}` }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Tahap", J.PERAN_PENDEK.ketua, J.PERAN_PENDEK.penguji1, J.PERAN_PENDEK.penguji2, "Nilai"].map((t, i) => h("th", { class: i ? "num" : "", text: t })))),
            h("tbody", null, nilai.map((n) => h("tr", null, h("td", { text: `${labelTahap({ ...n, program: r.program, jumlah_naskah: r.jumlah_naskah })}${n.percobaan > 1 ? " (percobaan ke-" + n.percobaan + ")" : ""}` }),
              h("td", { class: "num", text: f2(n.nilai_ketua) }), h("td", { class: "num", text: f2(n.nilai_penguji1) }),
              h("td", { class: "num", text: f2(n.nilai_penguji2) }), h("td", { class: "num", text: f2(n.nilai_ujian) })))))),
          h("p", null, h("b", { text: "Nilai akhir: " }), r.nilai_ta === null ? "belum lengkap" : `${f2(r.nilai_ta)} (${r.huruf})`),
          pi.length ? h("p", { class: "small muted", text: "PI: " + pi.map((p) => `${p.pi} ${f2(p.rata)}`).join(" · ") }) : null),
        h("div", { class: "dlg-foot" },
          isAdmin ? h("a", { class: "btn btn-ghost", href: R(`/admin/ta/${r.tugas_akhir_id}`), text: "Buka di admin", on: { click: () => dlg.close() } }) : null,
          h("button", { class: "btn btn-primary", type: "button", text: "Tutup", on: { click: () => dlg.close() } })));
    } catch (e) {
      dlg.close(); toast(pesanError(e), "bad");
    }
  }

  /* ================================================================ REKAP — DISERTASI */
  const URUT_REKAP_DIS = { nama_asc: "Nama A–Z", nim_asc: "NIM", tertutup_desc: "Ujian tertutup terbaru", lengkap_desc: "Komponen terlengkap" };
  async function viewRekapDisertasi() {
    memuat();
    const fr = st("rekap", { cari: "", status: "", urut: "nama_asc", page: 1, size: 20 });
    const [data, ta, dosen] = await Promise.all([q(SP().from("v_rekap_disertasi").select("*")),
      q(SP().from("v_ta").select("id,pembimbing_id").eq("jenis", "disertasi")), dosenList()]);
    const pendek = Object.fromEntries(dosen.map((d) => [d.orang_id, d.nama]));
    const pbBy = Object.fromEntries(ta.map((t) => [t.id, t.pembimbing_id]));
    data.forEach((r) => { r.promotor_pendek = pendek[pbBy[r.tugas_akhir_id]] || r.promotor; });
    const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
    const sel = (r, t) => h("td", { class: "num nowrap" }, r["nilai_" + t] === null ? h("span", { class: "muted", text: "—" })
      : [f2(r["nilai_" + t]), " ", h("span", { class: "badge " + (r["huruf_" + t] ? "ok" : "dim"), text: r["huruf_" + t] || "-" })]);
    function saring() {
      const c = fr.cari.toLowerCase();
      let rows = data.filter((r) => (!c || [r.nama, r.nim, r.promotor, r.judul_akhir, r.judul_proposal].some((x) => String(x || "").toLowerCase().includes(c)))
        && (!fr.status || r.status === fr.status));
      if (fr.urut === "nama_asc") rows.sort((a, b) => String(a.nama).localeCompare(String(b.nama), "id"));
      else if (fr.urut === "nim_asc") rows.sort((a, b) => String(a.nim).localeCompare(String(b.nim)));
      else if (fr.urut === "tertutup_desc") rows = urutTanggal(rows, "tanggal_tertutup", true);
      else if (fr.urut === "lengkap_desc") rows.sort((a, b) => b.komponen_lengkap - a.komponen_lengkap);
      return rows;
    }
    function isiTabel() {
      const rows = saring();
      info.textContent = `${rows.length} dari ${data.length} mahasiswa`;
      const awal = (fr.page - 1) * fr.size;
      tbody.replaceChildren(...potong(rows, fr).map((r, i) => h("tr", { class: "click", tabindex: 0,
        on: { click: () => detailRekapDisertasi(r), keydown: (e) => e.key === "Enter" && detailRekapDisertasi(r) } },
        h("td", { class: "muted", text: awal + i + 1 }), h("td", { class: "nowrap", text: r.nim }), h("td", { text: r.nama }),
        h("td", { class: "small", title: r.promotor || "", text: r.promotor_pendek || "—" }), h("td", null, badgeStatusTA(r.status)),
        J.tahap.map((t) => sel(r, t)),
        h("td", { class: "num nowrap", text: `${r.komponen_lengkap}/8` }))));
      pagerBox.replaceChildren(pager(rows.length, fr, isiTabel));
    }
    function csv() {
      const esc = (v) => `"${String(v ?? "").replace(/"/g, '""')}"`;
      const n = (v) => v === null || v === undefined ? "" : Number(v).toFixed(2);
      const head = ["NIM", "Nama", "Promotor", "Status", ...J.tahap.flatMap((t) => [`Nilai ${TAHAP[t]}`, `Huruf ${TAHAP[t]}`]), "Jumlah publikasi", "Tgl Ujian Tertutup", "Judul"];
      const lines = [head.map(esc).join(",")].concat(saring().map((r) => [r.nim, r.nama, r.promotor, STATUS_TA[r.status],
        ...J.tahap.flatMap((t) => [n(r["nilai_" + t]), r["huruf_" + t] || ""]), r.jumlah_publikasi, r.tanggal_tertutup || "",
        r.judul_akhir || r.judul_proposal].map(esc).join(",")));
      const blob = new Blob(["\ufeff" + lines.join("\r\n")], { type: "text/csv;charset=utf-8" });
      const a = h("a", { href: URL.createObjectURL(blob), download: `Rekap Nilai Disertasi ${tglLokal()}.csv` });
      document.body.append(a); a.click(); a.remove();
    }
    const reset = () => { fr.page = 1; isiTabel(); };
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, promotor, judul…", value: fr.cari, on: { input: (e) => { fr.cari = e.target.value; reset(); } } });
    const status = h("select", { class: "input", on: { change: (e) => { fr.status = e.target.value; reset(); } } },
      h("option", { value: "", text: "Semua status" }), Object.entries(STATUS_TA).map(([k, v]) => h("option", { value: k, text: v, selected: fr.status === k })));
    const urut = h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { fr.urut = e.target.value; reset(); } } },
      Object.entries(URUT_REKAP_DIS).map(([k, v]) => h("option", { value: k, text: "Urut: " + v, selected: fr.urut === k })));
    tampil(
      kepala("Disertasi · Rekapitulasi", "Rekap Nilai Disertasi", lvl === "pemantau" ? "Mode pemantau: hanya melihat. Klik baris untuk rincian." : "Klik baris untuk melihat rincian nilai per penilai.",
        h("button", { class: "btn btn-outline", type: "button", text: "Unduh CSV", on: { click: csv } })),
      h("p", { class: "muted small", style: { marginBottom: "12px" },
        text: "Delapan komponen disertasi dinilai sendiri-sendiri (tanpa nilai akhir gabungan). Nilai komponen = rata-rata semua penilai dan muncul setelah semuanya final; Publikasi = rata-rata naskah publikasi. Nilai < 50 tidak berhuruf (-)." }),
      h("div", { class: "stats" },
        h("div", { class: "stat" }, h("b", { text: data.length }), h("span", { text: "Mahasiswa" })),
        h("div", { class: "stat" }, h("b", { text: data.filter((r) => r.status !== "selesai" && r.status !== "batal").length }), h("span", { text: "Sedang berjalan" })),
        h("div", { class: "stat" }, h("b", { text: data.filter((r) => r.komponen_lengkap === 8).length }), h("span", { text: "8 komponen lengkap" })),
        h("div", { class: "stat" }, h("b", { text: data.filter((r) => r.status === "selesai").length }), h("span", { text: "Selesai" }))),
      h("div", { class: "toolbar" }, cari, status, urut, info),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["#", "NIM", "Nama", "Promotor", "Status"].map((t) => h("th", { text: t })),
          J.tahap.map((t) => h("th", { class: "num", text: { komprehensif: "Kompre", seminar1: "Sem 1", seminar2: "Sem 2", kelayakan: "Kelayakan",
            publikasi: "Publikasi", tertutup: "Tertutup", naskah_akhir: "Naskah", kinerja: "Kinerja" }[t], title: TAHAP[t] })),
          h("th", { class: "num", text: "Lengkap" }))),
        tbody)),
      pagerBox);
    isiTabel();
  }

  async function detailRekapDisertasi(r) {
    const dlg = $("#dialog");
    dlg.classList.add("wide");
    dlg.onclose = () => dlg.classList.remove("wide");
    dlg.replaceChildren(h("div", { class: "dlg-body" }, h("span", { class: "spinner" })));
    dlg.showModal();
    try {
      const nilai = await q(SP().from("v_nilai_ujian").select("*").eq("tugas_akhir_id", r.tugas_akhir_id));
      const penguji = nilai.length ? await q(SP().from("v_penguji").select("ujian_id,peran,nama_gelar,nilai,dikunci,label_peran,urutan_peran").in("ujian_id", nilai.map((n) => n.ujian_id))) : [];
      nilai.sort((a, b) => J.tahap.indexOf(a.tahap) - J.tahap.indexOf(b.tahap) || a.ke - b.ke || a.percobaan - b.percobaan);
      dlg.replaceChildren(
        h("div", { class: "dlg-body" },
          h("h2", { text: r.nama }), h("p", { class: "muted", text: `${r.nim} · Promotor: ${r.promotor || "—"}` }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Komponen", "Penilai", "Nilai"].map((t, i) => h("th", { class: i === 2 ? "num" : "", text: t })))),
            h("tbody", null, nilai.map((n) => h("tr", null,
              h("td", { class: "nowrap" }, h("b", { text: labelTahap(n) + (n.percobaan > 1 ? ` (ke-${n.percobaan})` : "") }), h("div", { class: "small muted", text: tgl(n.tanggal) })),
              h("td", { class: "small" }, penguji.filter((p) => p.ujian_id === n.ujian_id).sort((a, b) => (a.urutan_peran || 0) - (b.urutan_peran || 0))
                .map((p) => h("div", { text: `${p.label_peran || PERAN[p.peran]}: ${p.nama_gelar} — ${p.dikunci ? f2(p.nilai) : "belum final"}` }))),
              h("td", { class: "num", text: f2(n.nilai_ujian) })))))),
          h("div", { class: "score-grid", style: { marginTop: "12px" } }, J.tahap.map((t) => h("div", null, h("b", { text: f2(r["nilai_" + t]) }),
            h("span", { text: `${TAHAP[t]}${r["huruf_" + t] ? " · " + r["huruf_" + t] : ""}` }))))),
        h("div", { class: "dlg-foot" },
          isAdmin ? h("a", { class: "btn btn-ghost", href: R(`/admin/ta/${r.tugas_akhir_id}`), text: "Buka di admin", on: { click: () => dlg.close() } }) : null,
          h("button", { class: "btn btn-primary", type: "button", text: "Tutup", on: { click: () => dlg.close() } })));
    } catch (e) { dlg.close(); toast(pesanError(e), "bad"); }
  }

  /* ================================================================ ADMIN — DAFTAR */
  const URUT_ADMIN = { diperbarui: "Terakhir diperbarui", jadwal: "Jadwal seminar terbaru", nama: "Nama A–Z", nim: "NIM" };
  /** Revisi belum selesai > 1 bulan setelah ujian (batas revisi pada BA = tanggal ujian + 1 bulan). */
  function revisiTerlambat(t) {
    const tp = t.status === "revisi_akhir" ? "akhir" : t.status === "revisi_proposal" ? "proposal" : null;
    const d = tp && t[tp + "_tanggal"];
    if (!d) return false;
    const batas = new Date(d + "T00:00:00"); batas.setMonth(batas.getMonth() + 1);
    return batas < new Date();
  }
  /** Tutup otomatis: jalankan penutupan (cadangan bila cron mati) lalu ambil ujian yang menunggu ditutup. */
  let infoTutup = { aturan: null, by: new Map() };
  async function cekTutupOtomatis() {
    infoTutup = { aturan: null, by: new Map() };
    try {
      const r = await q(SP().rpc("tutup_otomatis_cek", { p_jenis: JENIS }));
      infoTutup = { aturan: r.aturan, by: new Map((r.menunggu || []).map((x) => [x.ujian_id, x])) };
      if (r.ditutup > 0) toast(`${r.ditutup} ujian otomatis Selesai & dikunci (semua nilai sudah masuk lebih dari ${jedaTeks()}).`, "ok");
    } catch (e) { console.warn("tutup_otomatis_cek:", e); }
    return infoTutup;
  }
  function jedaTeks() {
    const m = String((infoTutup.aturan || {}).jeda || "24:00:00").match(/^(?:(\d+) days? )?(\d+):/);
    if (!m) return "24 jam";
    return [m[1] ? `${m[1]} hari` : "", Number(m[2]) ? `${Number(m[2])} jam` : ""].filter(Boolean).join(" ") || "24 jam";
  }
  const tglJam = (iso) => iso ? new Date(iso).toLocaleString("id-ID", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) : "—";
  function perluDicek(t) {
    return !!t.catatan_admin || revisiTerlambat(t) || !!t._tertahan
      || (t.status === "selesai" && J.tahap.some((tp) => Number(t[tp + "_final"]) < 3))
      || (t.status === "seminar_proposal" && !t.proposal_id)
      || (t.status === "seminar_akhir" && !t.akhir_id)
      || !t.pembimbing_id;
  }
  async function viewAdmin() {
    if (!isAdmin) return halamanError("Tidak diizinkan", `Halaman ini khusus admin SIPINTAS ${J.kecil}.`);
    if (JENIS === "disertasi") return viewAdminDisertasi();
    memuat();
    const fa = st("admin", { cari: "", status: "", cek: false, urut: "diperbarui", page: 1, size: 20 });
    await cekTutupOtomatis();                       // tutup ujian yang sudah lewat jeda sebelum daftar dimuat
    const [data, masuk] = await Promise.all([
      q(SP().from("v_ta").select("*").eq("jenis", JENIS).order("updated_at", { ascending: false })),
      J.pendaftaran ? q(SP().from("pendaftaran").select("tahap").eq("jenis", JENIS).eq("status", "baru")).catch(() => []) : Promise.resolve([]),
    ]);
    data.forEach((t) => { t._jadwal = [t.akhir_tanggal, t.proposal_tanggal].filter(Boolean).sort().pop() || null; t.publikasi_tanggal = t.akhir_tanggal;
      t._tertahan = J.tahap.some((tp) => (infoTutup.by.get(t[tp + "_id"]) || {}).tertahan) || !!(t.publikasi2_id && (infoTutup.by.get(t.publikasi2_id) || {}).tertahan); });
    const tbody = h("tbody"), pagerBox = h("div");
    const info = h("span", { class: "muted small" });
    const hitungStatus = (s) => data.filter((t) => t.status === s).length;
    const tiles = [
      ["", `Semua ${J.kecil}`, data.length],
      ["bimbingan", "Bimbingan (pra-proposal)", hitungStatus("bimbingan")],
      ["seminar_proposal", "Seminar proposal", hitungStatus("seminar_proposal")],
      ["seminar_akhir", STATUS_TA.seminar_akhir, hitungStatus("seminar_akhir")],
      ["revisi", "Masa revisi", hitungStatus("revisi_proposal") + hitungStatus("revisi_akhir")],
      ["selesai", "Selesai", hitungStatus("selesai")],
      ["cek", "Perlu dicek", data.filter(perluDicek).length],
    ];
    const tileEls = tiles.map(([k, label, n]) => h("button", { type: "button", class: "stat" + (k === "cek" ? " warn" : ""), dataset: { k },
      on: { click: () => { if (k === "cek") { fa.cek = !fa.cek; fa.status = ""; } else { fa.status = k; fa.cek = false; } fa.page = 1; aktifkanTile(); isiTabel(); } } },
      h("b", { text: n }), h("span", { text: label })));
    function aktifkanTile() { tileEls.forEach((t) => t.classList.toggle("active", t.dataset.k === "cek" ? fa.cek : (!fa.cek && t.dataset.k === fa.status))); }

    const sel = (tahap, t) => {
      const id = t[tahap + "_id"];
      if (!id) return h("span", { class: "muted small", text: "—" });
      const it = infoTutup.by.get(id);
      return h("div", { class: "small" }, h("div", { text: tgl(t[tahap + "_tanggal"]) }), progres(Number(t[tahap + "_final"])),
        t[tahap + "_dikunci"] ? h("span", { class: "badge dim", text: "dikunci" }) : null,
        it ? (it.tertahan || (!it.ba_terisi && infoTutup.aturan && infoTutup.aturan.wajib_ba)
            ? h("span", { class: "badge " + (it.tertahan ? "bad" : "warn"), title: `Semua nilai masuk ${tglJam(it.final_at)}. Ujian baru ditutup otomatis setelah hasil Berita Acara diisi.`, text: "BA belum diisi" })
          : h("span", { class: "badge info", title: `Semua nilai masuk ${tglJam(it.final_at)}. Bila tidak ditutup manual, ujian otomatis Selesai & dikunci.`, text: "otomatis selesai " + tglJam(it.tutup_at) })) : null);
    };
    // tesis MBR: naskah publikasi 1 & 2 (jadwal bisa berbeda dari seminar tesis; tanggalnya ada di halaman detail)
    const selMBR = (t) => h("div", { class: "small" }, [["publikasi", 1], ["publikasi2", 2]].map(([k, ke]) => {
      const id = t[k + "_id"];
      if (!id) return h("div", { class: "muted", text: `${ke}: —` });
      const it = infoTutup.by.get(id);
      return h("div", null, h("b", { text: `Naskah ${ke} ` }), progres(Number(t[k + "_final"])),
        t[k + "_dikunci"] ? h("span", { class: "badge dim", text: "dikunci" }) : null,
        it ? h("span", { class: "badge info", title: `Semua nilai masuk ${tglJam(it.final_at)}.`, text: "otomatis selesai " + tglJam(it.tutup_at) }) : null);
    }));
    function isiTabel() {
      const c = fa.cari.toLowerCase();
      let rows = data.filter((t) => (!c || [t.nama, t.nim, t.pembimbing, t.judul_proposal, t.judul_akhir].some((x) => String(x || "").toLowerCase().includes(c)))
        && (!fa.status || (fa.status === "revisi" ? t.status.startsWith("revisi") : t.status === fa.status))
        && (!fa.cek || perluDicek(t)));
      if (fa.urut === "jadwal") rows = urutTanggal(rows, "_jadwal", true);
      else if (fa.urut === "nama") rows = rows.slice().sort((a, b) => String(a.nama).localeCompare(String(b.nama), "id"));
      else if (fa.urut === "nim") rows = rows.slice().sort((a, b) => String(a.nim).localeCompare(String(b.nim)));
      info.textContent = `${rows.length} dari ${data.length}`;
      const buka = (t) => (location.hash = R(`/admin/ta/${t.id}`));
      tbody.replaceChildren(...potong(rows, fa).map((t) => h("tr", { class: "click", tabindex: 0, on: { click: () => buka(t), keydown: (e) => e.key === "Enter" && buka(t) } },
        h("td", { class: "nowrap", text: t.nim }),
        h("td", null, h("div", { style: { fontWeight: 700 }, text: t.nama }), lencanaMBR(t), perluDicek(t) ? h("span", { class: "badge warn", text: "Perlu dicek" }) : null,
          revisiTerlambat(t) ? h("span", { class: "badge bad", title: "Lebih dari 1 bulan sejak ujian; pertimbangkan sidang ulang", text: "Revisi > 1 bulan" }) : null),
        h("td", { class: "small", text: t.pembimbing || "— belum ada —" }),
        h("td", null, badgeStatusTA(t.status)), J.tahap.map((tp) => h("td", null, tp === "publikasi" && duaNaskah(t) ? selMBR(t) : sel(tp, t))))));
      pagerBox.replaceChildren(pager(rows.length, fa, isiTabel));
    }
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, pembimbing, judul…", value: fa.cari,
      on: { input: (e) => { fa.cari = e.target.value; fa.page = 1; isiTabel(); } } });
    const urut = h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { fa.urut = e.target.value; fa.page = 1; isiTabel(); } } },
      Object.entries(URUT_ADMIN).map(([k, v]) => h("option", { value: k, text: "Urut: " + v, selected: fa.urut === k })));
    tampil(
      kepala(`${J.nama} · Admin`, `Kelola Data ${J.nama}`, lvl === "superadmin" ? "Anda membuka mode admin sebagai superadmin (akses penuh)." : "Entri mahasiswa, jadwal seminar, penguji, dan status — tanpa menyentuh spreadsheet.",
        h("div", { class: "actions" },
          J.pendaftaran ? h("a", { class: "btn btn-outline", href: R("/admin/pendaftaran"), title: "Respons Google Form pendaftaran seminar proposal & seminar akhir" },
            "Pendaftaran seminar", masuk.length ? h("span", { class: "badge warn", style: { marginLeft: "6px" }, text: `${masuk.length} baru` }) : null) : null,
          J.pendaftaran ? h("a", { class: "btn btn-outline", href: R("/admin/jadwal"), text: J.jadwalPerMahasiswa ? "Jadwal seminar" : "Jadwal seminar (massal)" }) : null,
          h("a", { class: "btn btn-outline", href: R("/admin/bimbingan"), text: "Unggah bimbingan (CSV)" }),
          h("a", { class: "btn btn-primary", href: R("/admin/baru"), text: `+ Tambah ${J.kecil}` }))),
      h("div", { class: "stats" }, tileEls),
      h("div", { class: "toolbar" }, cari, urut, info),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["NIM", "Mahasiswa", "Pembimbing", "Status", ...J.tahap.map((t) => TAHAP[t])].map((t) => h("th", { text: t })))), tbody)),
      pagerBox);
    aktifkanTile();
    isiTabel();
  }

  /* ================================================================ ADMIN — DAFTAR DISERTASI */
  async function viewAdminDisertasi() {
    memuat();
    const fa = st("admin", { cari: "", status: "", grup: "", urut: "diperbarui", page: 1, size: 20 });
    const [data, rekap] = await Promise.all([
      q(SP().from("v_ta").select("*").eq("jenis", "disertasi").order("updated_at", { ascending: false })),
      q(SP().from("v_rekap_disertasi").select("tugas_akhir_id,komponen_lengkap")),
    ]);
    const ujian = data.length ? await q(SP().from("ujian").select("id,tugas_akhir_id,tahap,ke,percobaan,status,tanggal,dikunci").in("tugas_akhir_id", data.map((t) => t.id))) : [];
    const lengkap = Object.fromEntries(rekap.map((r) => [r.tugas_akhir_id, r.komponen_lengkap]));
    data.forEach((t) => {
      t._ujian = ujian.filter((u) => u.tugas_akhir_id === t.id && u.status !== "dibatalkan");
      t._aktif = t._ujian.filter((u) => u.status === "dijadwalkan").sort((a, b) => J.tahap.indexOf(a.tahap) - J.tahap.indexOf(b.tahap))[0] || null;
      t._jadwal = t._ujian.map((u) => u.tanggal).filter(Boolean).sort().pop() || null;
      t._lengkap = lengkap[t.id] || 0;
    });
    const cek = (t) => !!t.catatan_admin || !t.pembimbing_id
      || (J.tahap.includes(t.status) && !t._ujian.some((u) => u.tahap === t.status))
      || (t.status === "selesai" && t._lengkap < 8);
    const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
    const berjalan = (t) => t.status !== "selesai" && t.status !== "batal";
    const tiles = [["", "Semua disertasi", data.length], ["bimbingan", "Bimbingan (pra-komprehensif)", data.filter((t) => t.status === "bimbingan").length],
      ["berjalan", "Sedang berjalan", data.filter(berjalan).length],
      ["selesai", "Selesai", data.filter((t) => t.status === "selesai").length], ["cek", "Perlu dicek", data.filter(cek).length]];
    const tileEls = tiles.map(([k, label, n]) => h("button", { type: "button", class: "stat" + (k === "cek" ? " warn" : ""), dataset: { k },
      on: { click: () => { fa.grup = fa.grup === k ? "" : k; fa.page = 1; aktifkan(); isiTabel(); } } }, h("b", { text: n }), h("span", { text: label })));
    const aktifkan = () => tileEls.forEach((x) => x.classList.toggle("active", x.dataset.k === fa.grup));
    function isiTabel() {
      const c = fa.cari.toLowerCase();
      let rows = data.filter((t) => (!c || [t.nama, t.nim, t.pembimbing, t.judul_proposal, t.judul_akhir].some((x) => String(x || "").toLowerCase().includes(c)))
        && (!fa.status || t.status === fa.status)
        && (!fa.grup || (fa.grup === "cek" ? cek(t) : fa.grup === "berjalan" ? berjalan(t) : t.status === fa.grup)));
      if (fa.urut === "jadwal") rows = urutTanggal(rows, "_jadwal", true);
      else if (fa.urut === "nama") rows = rows.slice().sort((a, b) => String(a.nama).localeCompare(String(b.nama), "id"));
      else if (fa.urut === "nim") rows = rows.slice().sort((a, b) => String(a.nim).localeCompare(String(b.nim)));
      info.textContent = `${rows.length} dari ${data.length}`;
      const buka = (t) => (location.hash = R(`/admin/ta/${t.id}`));
      tbody.replaceChildren(...potong(rows, fa).map((t) => h("tr", { class: "click", tabindex: 0, on: { click: () => buka(t), keydown: (e) => e.key === "Enter" && buka(t) } },
        h("td", { class: "nowrap", text: t.nim }),
        h("td", null, h("div", { style: { fontWeight: 700 }, text: t.nama }), cek(t) ? h("span", { class: "badge warn", text: "Perlu dicek" }) : null),
        h("td", { class: "small", text: [t.pembimbing, t.pembimbing2, t.pembimbing3].filter(Boolean).join("; ") || "— belum ada —" }),
        h("td", null, badgeStatusTA(t.status)),
        h("td", { class: "small" }, t._aktif ? [h("div", { style: { fontWeight: 700 }, text: labelTahap(t._aktif) }), h("div", { text: tgl(t._aktif.tanggal) })] : h("span", { class: "muted", text: "—" })),
        h("td", { class: "num nowrap", text: `${t._lengkap}/8` }))));
      pagerBox.replaceChildren(pager(rows.length, fa, isiTabel));
    }
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, promotor, judul…", value: fa.cari,
      on: { input: (e) => { fa.cari = e.target.value; fa.page = 1; isiTabel(); } } });
    const status = h("select", { class: "input", on: { change: (e) => { fa.status = e.target.value; fa.page = 1; isiTabel(); } } },
      h("option", { value: "", text: "Semua status" }), Object.entries(STATUS_TA).map(([k, v]) => h("option", { value: k, text: v, selected: fa.status === k })));
    const urut = h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { fa.urut = e.target.value; fa.page = 1; isiTabel(); } } },
      Object.entries(URUT_ADMIN).map(([k, v]) => h("option", { value: k, text: "Urut: " + (k === "jadwal" ? "Jadwal ujian terbaru" : v), selected: fa.urut === k })));
    tampil(
      kepala("Disertasi · Admin", "Kelola Data Disertasi", lvl === "superadmin" ? "Anda membuka mode admin sebagai superadmin (akses penuh)." : "Entri mahasiswa S3, tim promotor, jadwal & penilai tiap tahap, publikasi, dan penguji eksternal — tanpa menyentuh spreadsheet.",
        h("div", { class: "actions" },
          h("button", { class: "btn btn-outline", type: "button", text: "+ Penguji eksternal", on: { click: async () => { await dialogTamu(); } } }),
          h("a", { class: "btn btn-outline", href: R("/admin/bimbingan"), text: "Unggah bimbingan (CSV)" }),
          h("a", { class: "btn btn-primary", href: R("/admin/baru"), text: "+ Tambah disertasi" }))),
      h("div", { class: "stats" }, tileEls),
      h("div", { class: "toolbar" }, cari, status, urut, info),
      h("div", { class: "table-wrap" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["NIM", "Mahasiswa", "Tim promotor", "Status", "Ujian berjalan", "Komponen"].map((t) => h("th", { text: t })))), tbody)),
      pagerBox);
    aktifkan();
    isiTabel();
  }

  /* ================================================================ ADMIN — TAMBAH */
  async function viewAdminBaru() {
    if (!isAdmin) return halamanError("Tidak diizinkan", `Halaman ini khusus admin SIPINTAS ${J.kecil}.`);
    memuat();
    const [dosen, tamu] = await Promise.all([dosenList(), JENIS === "disertasi" ? tamuList() : Promise.resolve(null)]);
    let mhs = null; // { orang_id, nama, email }
    const fNim = h("input", { class: "input", placeholder: "mis. " + J.contohNim, autocomplete: "off" });
    const hasilCek = h("div", { class: "span-all" });
    const fNama = h("input", { class: "input", placeholder: "Nama lengkap mahasiswa" });
    const fEmail = h("input", { class: "input", type: "email", placeholder: "nama@mail.ugm.ac.id (opsional)" });
    const blokBaru = h("div", { class: "form-grid span-all", hidden: true },
      h("div", { class: "field" }, h("label", { text: "Nama mahasiswa *" }), fNama),
      h("div", { class: "field" }, h("label", { text: "Email UGM" }), fEmail));
    const fPb = pilihDosen(dosen, null, `— pilih ${J.labelPb[0].toLowerCase()} —`, [], tamu);
    const fKo = J.jumlahPb > 2 ? [1, 2].map((i) => pilihDosen(dosen, null, "— tidak ada —", [], tamu)) : [];
    fPb.setAttribute("aria-label", J.labelPb[0]); fKo.forEach((x, i) => x.setAttribute("aria-label", J.labelPb[i + 1]));
    const tambahTamu = J.jumlahPb > 2 ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "+ Penguji/promotor eksternal",
      on: { click: async () => {
        const id = await dialogTamu(); if (!id) return;
        const t2 = await tamuList();
        [fPb, ...fKo].forEach((s) => isiPilihan(s, dosen, s.value || null, s === fPb ? `— pilih ${J.labelPb[0].toLowerCase()} —` : "— tidak ada —", [], t2));
      } } }) : null;
    const fJudul = h("textarea", { class: "input", rows: 2, placeholder: `Judul proposal ${J.kecil}` });
    const fLink = h("input", { class: "input", type: "url", placeholder: "https://drive.google.com/…" });
    const fStatus = h("select", { class: "input" }, Object.entries(STATUS_TA).filter(([k]) => k !== "batal").map(([k, v]) => h("option", { value: k, text: v })));
    const fJadwal = h("input", { class: "input", type: "date" });
    const fMulai = h("input", { class: "input", type: "date", value: tglLokal() });

    async function cek() {
      const nim = normNim(fNim.value);
      mhs = null; blokBaru.hidden = true;
      if (!nim) { hasilCek.replaceChildren(h("div", { class: "notice bad", text: "Format NIM tidak valid. Contoh: " + J.contohNim })); return; }
      fNim.value = nim;
      try {
        const m = (await q(CORE().from("mahasiswa").select("orang_id,nim,angkatan").eq("nim", nim)))[0];
        if (!m) {
          blokBaru.hidden = false;
          hasilCek.replaceChildren(h("div", { class: "notice info", text: "NIM belum terdaftar di MyDTGD. Isi nama (dan email bila ada) — mahasiswa akan ditambahkan otomatis." }));
          return;
        }
        const o = (await q(CORE().from("orang").select("nama,email").eq("id", m.orang_id)))[0] || {};
        const ada = (await q(SP().from("tugas_akhir").select("id").eq("mahasiswa_id", m.orang_id).eq("jenis", JENIS)))[0];
        if (ada) {
          hasilCek.replaceChildren(h("div", { class: "notice warn" }, `${o.nama} sudah memiliki data ${J.kecil}. `, h("a", { href: R(`/admin/ta/${ada.id}`), text: "Buka datanya →" })));
          return;
        }
        mhs = { orang_id: m.orang_id, nama: o.nama, email: o.email };
        hasilCek.replaceChildren(h("div", { class: "notice ok", text: `Ditemukan: ${o.nama}${o.email ? " · " + o.email : ""}` }));
      } catch (e) { toast(pesanError(e), "bad"); }
    }

    async function simpan() {
      const nim = normNim(fNim.value);
      if (!nim) return toast("Isi NIM yang valid lalu klik Cek.", "bad");
      if (!mhs && blokBaru.hidden) return toast("Klik Cek NIM terlebih dahulu.", "bad");
      if (!mhs && !fNama.value.trim()) return toast("Nama mahasiswa wajib diisi.", "bad");
      if (!fPb.value) return toast(`Pilih ${J.labelPb[0].toLowerCase()}.`, "bad");
      const pbs = [fPb.value, ...fKo.map((s) => s.value)].filter(Boolean);
      if (new Set(pbs).size !== pbs.length) return toast("Promotor dan ko-promotor tidak boleh orang yang sama.", "bad");
      const link = fLink.value.trim();
      if (link && !/^https:\/\//.test(link)) return toast("Tautan harus diawali https://", "bad");
      try {
        btn.disabled = true;
        const mid = mhs ? mhs.orang_id : await q(SP().rpc("tambah_mahasiswa", { p_nim: nim, p_nama: fNama.value.trim(), p_email: fEmail.value.trim() || null, p_angkatan: null, p_jenjang: J.jenjang }));
        const t = await q(SP().from("tugas_akhir").insert({ jenis: JENIS, mahasiswa_id: mid, status: fStatus.value, judul_proposal: fJudul.value.trim() || null, link_proposal: link || null,
          tanggal_mulai: fMulai.value || null }).select("id").single());
        await q(SP().from("pembimbing").insert({ tugas_akhir_id: t.id, urutan: 1, orang_id: fPb.value }));
        for (const [i, s] of fKo.entries()) if (s.value) await q(SP().from("pembimbing").insert({ tugas_akhir_id: t.id, urutan: i + 2, orang_id: s.value }));
        if (fJadwal.value) await q(SP().from("ujian").insert({ tugas_akhir_id: t.id, tahap: J.tahap[0], tanggal: fJadwal.value }));
        toast(`Data ${J.kecil} ditambahkan.`, "ok");
        location.hash = R(`/admin/ta/${t.id}`);
      } catch (e) { toast(pesanError(e), "bad"); btn.disabled = false; }
    }
    const btn = h("button", { class: "btn btn-primary", type: "button", text: "Simpan", on: { click: simpan } });
    tampil(
      kembali(R("/admin"), "Kembali ke daftar"),
      kepala(`Admin · ${J.nama}`, `Tambah data ${J.kecil}`),
      h("div", { class: "card" },
        h("div", { class: "form-grid" },
          h("div", { class: "field" }, h("label", { text: "NIM *" }), h("div", { class: "actions", style: { flexWrap: "nowrap" } }, fNim,
            h("button", { class: "btn btn-outline", type: "button", text: "Cek", on: { click: cek } }))),
          hasilCek, blokBaru,
          h("div", { class: "field" }, h("label", { text: J.labelPb[0] + " *" }), fPb, h("span", { class: "hint", text: JENIS === "disertasi"
            ? "Promotor dan Ko-Promotor otomatis menjadi penilai pada tahap yang melibatkan tim promotor." : `Otomatis menjadi ${J.slotNama} di setiap ujian.` })),
          h("div", { class: "field" }, h("label", { text: "Status" }), fStatus,
            h("span", { class: "hint", text: `“${STATUS_TA.bimbingan}” = sudah punya pembimbing, belum ${TAHAP[J.tahap[0]].toLowerCase()}. Status maju otomatis saat jadwal dibuat.` })),
          h("div", { class: "field" }, h("label", { text: "Mulai bimbingan" }), fMulai,
            h("span", { class: "hint", text: "Tanggal penetapan pembimbing — dipakai menghitung beban bimbingan dosen per semester." })),
          fKo.map((s, i) => h("div", { class: "field" }, h("label", { text: J.labelPb[i + 1] }), s)),
          tambahTamu ? h("div", { class: "field span-all" }, tambahTamu) : null,
          h("div", { class: "field span-all" }, h("label", { text: "Judul proposal" }), fJudul),
          h("div", { class: "field" }, h("label", { text: "Tautan berkas proposal" }), fLink),
          h("div", { class: "field" }, h("label", { text: `Tanggal ${TAHAP[J.tahap[0]].toLowerCase()} (opsional)` }), fJadwal,
            h("span", { class: "hint", text: `Bila diisi, jadwal ${TAHAP[J.tahap[0]].toLowerCase()} langsung dibuat. Penguji lain diatur di halaman berikutnya.` }))),
        h("div", { class: "actions end", style: { marginTop: "18px" } }, btn)));
    fNim.addEventListener("keydown", (e) => { if (e.key === "Enter") cek(); });
  }

  /* ================================================================ ADMIN — UNGGAH BIMBINGAN (CSV) */
  /** Urai CSV: pemisah ; , atau tab dideteksi dari baris judul; mendukung tanda kutip & BOM. */
  function uraiCsvTA(teks) {
    teks = String(teks || "").replace(/^﻿/, "");
    const baris1 = teks.split(/\r?\n/).find((l) => l.trim()) || "";
    const hitung = (ch) => { let n = 0, k = false; for (const c of baris1) { if (c === '"') k = !k; else if (c === ch && !k) n++; } return n; };
    const kand = [[";", hitung(";")], [",", hitung(",")], ["\t", hitung("\t")]].sort((a, b) => b[1] - a[1]);
    const sep = kand[0][1] ? kand[0][0] : ",";
    const rows = []; let row = [], sel = "", kutip = false;
    for (let i = 0; i < teks.length; i++) {
      const c = teks[i];
      if (kutip) { if (c === '"') { if (teks[i + 1] === '"') { sel += '"'; i++; } else kutip = false; } else sel += c; }
      else if (c === '"') kutip = true;
      else if (c === sep) { row.push(sel); sel = ""; }
      else if (c === "\n" || c === "\r") { if (c === "\r" && teks[i + 1] === "\n") i++; row.push(sel); rows.push(row); row = []; sel = ""; }
      else sel += c;
    }
    if (sel !== "" || row.length) { row.push(sel); rows.push(row); }
    return { sep, rows: rows.filter((r) => r.some((x) => String(x).trim() !== "")) };
  }
  /** "15/08/2026", "15-8-2026", "2026-08-15" → "2026-08-15"; teks lain dikirim apa adanya (server menolak dengan pesan). */
  function tanggalIsoTA(v) {
    const t = String(v || "").trim();
    let m = t.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/);
    if (m) return `${m[1]}-${m[2].padStart(2, "0")}-${m[3].padStart(2, "0")}`;
    m = t.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})$/);
    if (m) return `${m[3]}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}`;
    return t;
  }
  const ALIAS_BIMBINGAN = {
    nim: ["nim"], nama: ["nama", "namamahasiswa", "mahasiswa"], email: ["email", "emailugm", "surel", "emailmahasiswa"],
    pembimbing1: ["pembimbing1", "pembimbingutama", "promotor", "dosenpembimbing", "pembimbing", "kodepembimbing1"],
    pembimbing2: ["pembimbing2", "pembimbingpendamping", "kopromotor1", "kopromotor", "kodepembimbing2"],
    pembimbing3: ["pembimbing3", "kopromotor2", "kodepembimbing3"],
    judul: ["judul", "judulproposal", "judulpenelitian", "topik"],
    tanggal_mulai: ["tanggalmulai", "mulaibimbingan", "tanggalsk", "mulai", "tanggal"],
  };
  async function viewAdminBimbingan() {
    if (!isAdmin) return halamanError("Tidak diizinkan", `Halaman ini khusus admin SIPINTAS ${J.kecil}.`);
    const kunci = (x) => String(x || "").toLowerCase().replace(/[\s_\-.()/:,]/g, "");
    const lbl = J.labelPb;
    const fFile = h("input", { class: "input", type: "file", accept: ".csv,.txt,text/csv", "aria-label": "File CSV" });
    const fTeks = h("textarea", { class: "input", rows: 7, "aria-label": "Isi CSV",
      placeholder: `nim;nama;email;pembimbing1;pembimbing2;judul;tanggal_mulai\n${J.contohNim};Nama Mahasiswa;;TAD;HST;Judul rencana penelitian;01/09/2026` });
    const hasil = h("div");
    let payload = null;
    const btnPeriksa = h("button", { class: "btn btn-outline", type: "button", text: "Periksa", on: { click: () => proses(false) } });
    const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan ke database", disabled: true, on: { click: () => proses(true) } });
    const reset = () => { payload = null; btnSimpan.disabled = true; };
    fFile.addEventListener("change", () => { reset(); if (fFile.files.length) fTeks.value = ""; });
    fTeks.addEventListener("input", () => { reset(); if (fTeks.value) fFile.value = ""; });

    function siapkan(teks) {
      const { sep, rows } = uraiCsvTA(teks);
      if (rows.length < 2) throw new Error("File harus berisi baris judul dan minimal satu baris data.");
      const iJudul = rows.findIndex((r) => r.some((c) => kunci(c) === "nim"));
      if (iJudul < 0) throw new Error("Kolom wajib “nim” tidak ditemukan di baris judul.");
      const peta = {}, abaikan = [];
      rows[iJudul].forEach((c, i) => {
        const k = Object.keys(ALIAS_BIMBINGAN).find((key) => ALIAS_BIMBINGAN[key].includes(kunci(c)));
        if (k && !(k in peta)) peta[k] = i; else if (String(c).trim()) abaikan.push(String(c).trim());
      });
      if (!("pembimbing1" in peta)) throw new Error("Kolom wajib “pembimbing1” (kode dosen atau email) tidak ditemukan.");
      const data = rows.slice(iJudul + 1).map((r) => {
        const o = {};
        Object.entries(peta).forEach(([k, i]) => { o[k] = String(r[i] ?? "").trim(); });
        if (o.tanggal_mulai) o.tanggal_mulai = tanggalIsoTA(o.tanggal_mulai);
        return o;
      }).filter((o) => o.nim);
      return { data, sep, abaikan, kolom: Object.keys(peta), awal: iJudul + 2 };
    }
    async function proses(simpan) {
      try {
        btnPeriksa.disabled = btnSimpan.disabled = true;
        if (!payload) {
          const teks = fFile.files && fFile.files[0] ? await fFile.files[0].text() : fTeks.value;
          if (!teks.trim()) throw new Error("Pilih file CSV atau tempel isinya terlebih dahulu.");
          payload = siapkan(teks);
        }
        if (simpan && !(await dialog({ title: "Simpan data bimbingan?", ok: "Simpan",
          body: `Mahasiswa baru ditambahkan ke MyDTGD dan ${J.kecil} tercatat dengan status “${STATUS_TA.bimbingan}”. ${J.nama} yang sudah berjalan tidak diubah.` }))) {
          btnPeriksa.disabled = false; btnSimpan.disabled = false; return;
        }
        const res = await q(SP().rpc("impor_bimbingan", { p_jenis: JENIS, p_baris: payload.data, p_simpan: simpan }));
        const brs = (n) => `baris ${payload.awal + n - 1}`;
        const rk = res.ringkasan || {};
        hasil.replaceChildren(...[
          h("p", { class: "muted small", text: `Terbaca ${payload.data.length} baris · pemisah “${payload.sep === "\t" ? "tab" : payload.sep}” · kolom: ${payload.kolom.join(", ")}` +
            (payload.abaikan.length ? ` · diabaikan: ${payload.abaikan.join(", ")}` : "") }),
          h("div", { class: "stats" }, [["baru", `${J.nama} baru`], ["diperbarui", "Diperbarui"], ["dilewati", "Dilewati"], ["mahasiswa_baru", "Mahasiswa baru"]]
            .map(([k, t]) => h("div", { class: "stat" }, h("b", { text: rk[k] ?? 0 }), h("span", { text: t })))),
          res.galat.length ? h("div", { class: "notice bad", style: { flexDirection: "column" } }, h("b", { text: `${res.galat.length} galat — perbaiki lalu periksa ulang (belum ada yang disimpan):` }),
            h("ul", null, res.galat.map((g) => h("li", { text: `${brs(g.baris)}: ${g.pesan}` })))) : null,
          res.peringatan.length ? h("div", { class: "notice warn", style: { flexDirection: "column" } }, h("b", { text: "Catatan:" }),
            h("ul", null, res.peringatan.map((g) => h("li", { text: `${brs(g.baris)}: ${g.pesan}` })))) : null,
          !res.galat.length && !res.disimpan ? h("div", { class: "notice ok", text: "Tidak ada galat. Klik “Simpan ke database” untuk menyimpan." }) : null,
          res.disimpan ? h("div", { class: "notice ok" }, h("span", null, "Tersimpan. ", h("a", { href: R("/admin"), text: `Lihat daftar ${J.kecil} →` }))) : null].filter(Boolean));
        btnPeriksa.disabled = false;
        btnSimpan.disabled = !!res.galat.length || res.disimpan;
        if (res.disimpan) { toast("Data bimbingan tersimpan.", "ok"); payload = null; fFile.value = ""; }
      } catch (e) { toast(pesanError(e), "bad"); btnPeriksa.disabled = false; }
    }
    const kolom3 = J.jumlahPb > 2;
    tampil(
      kembali(R("/admin"), "Kembali ke daftar"),
      kepala(`Admin · ${J.nama}`, "Unggah data bimbingan (CSV)",
        `Mahasiswa yang sudah mendapat ${lbl[0].toLowerCase()} tetapi belum ${TAHAP[J.tahap[0]].toLowerCase()} — agar beban bimbingan dosen di Dashboard Eksekutif lengkap.`),
      h("div", { class: "card" }, h("h2", { text: "1. Siapkan file" }),
        h("p", null, "Satu baris per mahasiswa. Kolom: ", h("code", { text: `nim, nama, email, pembimbing1, pembimbing2${kolom3 ? ", pembimbing3" : ""}, judul, tanggal_mulai` }), "."),
        h("ul", { class: "kk-list", style: { maxHeight: "none", margin: "8px 0" } },
          h("li", { text: `Wajib: nim dan pembimbing1 (${lbl[0]}). Nama wajib bila NIM belum terdaftar di MyDTGD; email opsional.` }),
          h("li", { text: `pembimbing1/2${kolom3 ? "/3" : ""} = kode dosen 3 huruf (mis. TAD) atau email dosen${kolom3 ? "; promotor eksternal memakai email yang terdaftar sebagai penguji eksternal" : ""}. Urutan: ${lbl.join(", ")}.` }),
          h("li", { text: "tanggal_mulai = tanggal penetapan pembimbing (DD/MM/YYYY atau YYYY-MM-DD). Kosong = hari ini." }),
          h("li", { text: "Pemisah koma, titik koma, atau tab (salin langsung dari Excel/Google Sheets)." }),
          h("li", { text: `${J.nama} yang sudah tercatat dan sudah punya jadwal ujian tidak diubah; yang masih “bimbingan” diperbarui. Status maju otomatis saat admin membuat jadwal ${TAHAP[J.tahap[0]].toLowerCase()}.` })),
        h("div", { class: "actions", style: { marginTop: "10px" } },
          h("a", { class: "btn btn-outline btn-sm", href: "assets/template/bimbingan_ta.csv", download: `template_bimbingan_${JENIS}.csv`, text: "Unduh template CSV" }))),
      h("div", { class: "card" }, h("h2", { text: "2. Unggah & periksa" }),
        h("div", { class: "form-grid" },
          h("div", { class: "field span-all" }, h("label", { text: "File CSV" }), fFile),
          h("div", { class: "field span-all" }, h("label", { text: "…atau tempel isi CSV / salin dari Excel" }), fTeks)),
        h("div", { class: "actions end", style: { marginTop: "12px" } }, btnPeriksa, btnSimpan),
        hasil));
  }

  /* ================================================================ ADMIN — PENDAFTARAN SEMINAR (Google Form) */
  /** "13/11/2026 09:59:19", "24/07/2026 8:30:04", "2026-11-13 09:59", ISO → ISO berzona WIB; null bila tak terbaca. */
  function waktuIsoWIB(v) {
    const t = String(v || "").trim();
    let m = t.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})(?:[ T,]+(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?)?$/);
    if (m) return `${m[3]}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}T${(m[4] || "0").padStart(2, "0")}:${m[5] || "00"}:${m[6] || "00"}+07:00`;
    m = t.match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?$/);
    if (m) return `${m[1]}-${m[2]}-${m[3]}T${(m[4] || "0").padStart(2, "0")}:${m[5] || "00"}:${m[6] || "00"}+07:00`;
    const d = new Date(t);
    return t && !isNaN(d) ? d.toISOString() : null;
  }
  const tglJamWIB = (iso) => iso ? new Date(iso).toLocaleString("id-ID", { timeZone: "Asia/Jakarta", day: "2-digit", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) : "—";

  /** Tesis: ringkasan kolom L-S form (Jalur Mahasiswa + publikasi 1/2) di kotak masuk pendaftaran. */
  function infoJalurForm(r) {
    const potongTeks = (t, n) => { t = String(t || ""); return t.length > n ? t.slice(0, n - 1) + "…" : t; };
    const pf = r.publikasi_form || {};
    if (!r.jalur_mahasiswa && !pf["1"] && !pf["2"]) return null;
    const pub = (ke) => {
      const x = pf[ke]; if (!x) return null;
      return `Publikasi ${ke}: ${[x.jalur, x.status && `(${x.status})`].filter(Boolean).join(" ")}${x.nama ? " – " + potongTeks(x.nama, 60) : ""}`;
    };
    const mbr = /mbr|research/i.test(r.jalur_mahasiswa || "");
    return h("div", { class: "hint" },
      r.jalur_mahasiswa ? h("span", { class: "badge " + (mbr ? "info" : "dim"), text: mbr ? "MBR" : r.jalur_mahasiswa }) : null, " ",
      [pub("1"), pub("2")].filter(Boolean).join(" · "),
      pf["2"] && pf["2"].judul ? h("div", { text: "Artikel 2: " + potongTeks(pf["2"].judul, 120) }) : null);
  }

  /** Peta judul kolom → field. Mengenali Google Form proposal/seminar akhir skripsi dan template sederhana. */
  function petaKolomPendaftaran(judul, tahap) {
    const k = judul.map((c) => String(c || "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim());
    const cari = (uji) => k.findIndex((x, i) => x && uji(x, i));
    const p = {};
    p.waktu = cari((x) => /^(timestamp|waktu|cap waktu|tanggal daftar|stempel waktu)\b/.test(x));
    p.nim = cari((x) => /^nim\b/.test(x));
    p.nama = cari((x) => /^nama\b/.test(x) && !/dosen|pembimbing|jurnal|konferensi|publikasi|venue/.test(x));
    p.email = cari((x) => /^(email|e mail|alamat email|surel)\b/.test(x) && /ugm/.test(x));       // utamakan "Email UGM"
    if (p.email < 0) p.email = cari((x) => /^(email|e mail|alamat email|surel)\b/.test(x));
    p.judul = cari((x) => /^judul/.test(x) && !/artikel|publikasi/.test(x));
    p.judul_lama = cari((x) => /^judul/.test(x));
    // form tesis (satu form dua tahap): "Daftar Seminar" = Proposal Tesis | Tesis; judul per tahap
    p.daftar = cari((x) => /^daftar (seminar|ujian)|^jenis (seminar|ujian)|^tahap\b|^daftar_seminar/.test(x));
    p.judul_proposal = cari((x) => /^judul proposal/.test(x));
    p.judul_akhir = cari((x) => /^judul (tesis|skripsi|disertasi)\b/.test(x));
    // tesis (form 18 Des, kolom L-S): Jalur Mahasiswa, Jalur/Status/Nama Jurnal-Konferensi Publikasi 1 & 2, Judul Artikel Naskah 2
    p.judul_artikel2 = cari((x) => /^judul artikel/.test(x) && /\b2$|publikasi ?2$/.test(x));
    p.judul_artikel = cari((x, i) => /^judul artikel|naskah publikasi/.test(x) && i !== p.judul_artikel2);
    p.jalur_mahasiswa = cari((x) => /^jalur mahasiswa|^jalur program|^program( studi| magister)?$/.test(x));
    for (const ke of [1, 2]) {
      p["jalur_publikasi" + ke] = cari((x) => new RegExp(`^jalur publikasi ?${ke}\\b`).test(x));
      p["status_publikasi" + ke] = cari((x) => new RegExp(`^status publikasi ?${ke}\\b`).test(x));
      p["nama_publikasi" + ke] = cari((x) => /^nama (jurnal|konferensi|publikasi|venue)/.test(x) && new RegExp(`(^|\\D)${ke}$`).test(x));
    }
    p.judul_en = cari((x) => /^title\b/.test(x));
    p.pembimbing = cari((x) => /pembimbing/.test(x) && /utama/.test(x));
    if (p.pembimbing < 0) p.pembimbing = cari((x) => /^(dosen )?pembimbing( skripsi| tesis)?$|^dosen pembimbing$|^pembimbing ?1$|^dosen pembimbing (skripsi|tesis)$|^dosen_?pembimbing/.test(x) && !/akademik|pendamping/.test(x));
    p.pembimbing_cadangan = cari((x, i) => /^dosen pembimbing skripsi$/.test(x) && i !== p.pembimbing);
    p.pembimbing2 = cari((x) => /pendamping|^pembimbing ?2$/.test(x));
    if (tahap === "proposal") {
      p.link_berkas = cari((x) => /proposal/.test(x) && /pdf/.test(x));
      p.link_berkas2 = cari((x) => /proposal/.test(x) && /word/.test(x));
    } else {
      p.link_berkas = cari((x) => /^draf skripsi|^naskah|^draft/.test(x));
      p.link_berkas2 = cari((x) => /^halaman judul/.test(x));
    }
    if (p.link_berkas < 0) p.link_berkas = cari((x) => /^(link|tautan) ?(berkas|naskah|proposal)?/.test(x));
    p.lab = cari((x) => /afiliasi|laboratorium|kbk/.test(x));
    p.keterangan = cari((x) => /^keterangan/.test(x));
    return p;
  }

  async function viewAdminPendaftaran(params) {
    if (!isAdmin) return halamanError("Tidak diizinkan", `Halaman ini khusus admin SIPINTAS ${J.kecil}.`);
    if (!J.pendaftaran) return halamanError("Belum tersedia", `Kotak masuk pendaftaran belum diaktifkan untuk ${J.kecil}.`);
    const tahap = params.get("tahap") === "akhir" ? "akhir" : "proposal";
    const NAMA_TAHAP = { proposal: TAHAP.proposal, akhir: TAHAP.akhir };
    memuat();
    const fs = st("pendaftaran_" + tahap, { status: "baru", cari: "", page: 1, size: 20 });
    const [rows, jumlah, dosen, token] = await Promise.all([
      q(SP().from("v_pendaftaran").select("*").eq("jenis", JENIS).eq("tahap", tahap).order("waktu", { ascending: false }).limit(5000)),
      q(SP().from("pendaftaran").select("tahap").eq("jenis", JENIS).eq("status", "baru")),
      dosenList(),
      q(SP().rpc("ta_status_token_gform", { p_jenis: JENIS })).catch(() => null),
    ]);
    const nBaru = { proposal: 0, akhir: 0 };
    jumlah.forEach((r) => { nBaru[r.tahap] = (nBaru[r.tahap] || 0) + 1; });
    const ubahan = {};                  // koreksi admin per id: { nim, pembimbing_id }
    const pilih = new Set();

    // --- rencana tindakan (tampilan; keputusan akhir tetap di server)
    function rencana(r) {
      const pb = (ubahan[r.id] || {}).pembimbing_id || r.pembimbing_id;
      const nimOk = (ubahan[r.id] || {}).nim || r.nim || r.nim_terdaftar;
      if (rows.some((x) => x.status === "baru" && x.kunci_nim === r.kunci_nim && x.waktu > r.waktu)) return ["dim", "Digantikan respons yang lebih baru"];
      if (!nimOk) return ["bad", "NIM tidak lengkap — isi NIM"];
      if (!r.ta_id) {
        if (!pb) return ["bad", "Pilih pembimbing"];
        return ["ok", tahap === "proposal" ? "Buat data baru" : "Buat data baru (tanpa riwayat proposal)"];
      }
      const s = r.ta_status;
      if (tahap === "proposal") {
        if (s === "bimbingan") return ["ok", "Naikkan: bimbingan → seminar proposal"];
        if (s === "seminar_proposal" && !Number(r.ta_ujian_tahap)) return ["ok", "Perbarui judul/berkas"];
        return ["dim", `Sudah tercatat (${STATUS_TA[s] || s})`];
      }
      if (["bimbingan", "seminar_proposal", "revisi_proposal"].includes(s)) return ["ok", `${STATUS_TA[s] || s} → ${TAHAP.akhir.toLowerCase()}`];
      if (s === "seminar_akhir") return ["ok", "Perbarui judul/naskah"];
      return ["dim", `Sudah tercatat (${STATUS_TA[s] || s})`];
    }
    const siap = (r) => r.status === "baru" && rencana(r)[0] !== "bad";

    const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
    const cbSemua = h("input", { type: "checkbox", "aria-label": "Pilih semua di halaman ini" });
    const btnProses = h("button", { class: "btn btn-primary", type: "button", disabled: true, on: { click: () => proses() } });
    const btnAbaikan = h("button", { class: "btn btn-outline", type: "button", disabled: true, text: "Abaikan", on: { click: () => tandai("diabaikan") } });
    const btnKembalikan = h("button", { class: "btn btn-outline", type: "button", disabled: true, text: "Kembalikan ke kotak masuk", on: { click: () => tandai("baru") } });
    const btnSiap = h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Pilih semua yang siap", on: { click: () => {
      saring().filter(siap).forEach((r) => pilih.add(r.id)); isiTabel(); } } });
    const hasilBox = h("div");
    function segarTombol() {
      const n = pilih.size;
      btnProses.textContent = n ? `Proses ${n} pendaftaran` : "Proses terpilih";
      btnProses.disabled = !n || fs.status !== "baru";
      btnAbaikan.disabled = !n || fs.status !== "baru";
      btnKembalikan.disabled = !n || fs.status !== "diabaikan";
      btnKembalikan.hidden = fs.status !== "diabaikan";
      btnAbaikan.hidden = btnProses.hidden = btnSiap.hidden = fs.status !== "baru";
    }
    function saring() {
      const c = fs.cari.toLowerCase();
      return rows.filter((r) => (fs.status === "semua" || r.status === fs.status)
        && (!c || [r.nim_asli, r.nim, r.nama, r.nama_terdaftar, r.judul, r.pembimbing_teks].some((x) => String(x || "").toLowerCase().includes(c))));
    }
    function selPembimbing(r) {
      if (r.status !== "baru") return h("span", { class: "small", text: r.pembimbing_nama || r.pembimbing_teks || "—" });
      const nilai = (ubahan[r.id] || {}).pembimbing_id || r.pembimbing_id || "";
      const s = pilihDosen(dosen, nilai || null, "— pilih pembimbing —");
      s.classList.add("input-sm");
      if (!nilai && r.ta_pembimbing_id) s.value = "";
      s.addEventListener("change", () => { (ubahan[r.id] ||= {}).pembimbing_id = s.value || null; isiTabel(); });
      return h("div", null, s, r.pembimbing_teks && !r.pembimbing_id ? h("div", { class: "hint", text: `Form: “${potongTeks(r.pembimbing_teks, 60)}” — tidak dikenali` }) : null);
    }
    const potongTeks = (t, n) => String(t || "").length > n ? String(t).slice(0, n - 1) + "…" : String(t || "");
    function selNim(r) {
      const nim = r.nim || r.nim_terdaftar;
      if (nim || r.status !== "baru") return h("div", { class: "nowrap small", text: nim || r.nim_asli });
      const inp = h("input", { class: "input input-sm", placeholder: "NIM lengkap", value: (ubahan[r.id] || {}).nim || "", "aria-label": "NIM lengkap",
        on: { change: () => { const v = normNim(inp.value); inp.value = v || inp.value; (ubahan[r.id] ||= {}).nim = v || null; isiTabel(); } } });
      return h("div", null, inp, h("div", { class: "hint", text: `Form: ${r.nim_asli}` }));
    }
    function isiTabel() {
      const data = saring();
      info.textContent = `${data.length} pendaftaran`;
      const halaman = potong(data, fs);
      cbSemua.checked = halaman.length > 0 && halaman.every((r) => pilih.has(r.id));
      tbody.replaceChildren(...(halaman.length ? halaman.map((r) => {
        const [kls, teks] = r.status === "baru" ? rencana(r) : [r.status === "diproses" ? "ok" : "dim", r.hasil || r.status];
        const cb = h("input", { type: "checkbox", checked: pilih.has(r.id), "aria-label": "Pilih " + (r.nama || r.nim_asli),
          on: { change: () => { cb.checked ? pilih.add(r.id) : pilih.delete(r.id); segarTombol(); } } });
        return h("tr", null,
          h("td", null, fs.status === "semua" || fs.status === "diproses" ? null : cb),
          h("td", { class: "nowrap small", text: tglJamWIB(r.waktu) }),
          h("td", null, h("div", { style: { fontWeight: 700 }, text: r.nama_terdaftar || r.nama || "—" }), selNim(r),
            !r.mahasiswa_id && r.status === "baru" ? h("span", { class: "badge info", text: "mahasiswa baru" }) : null,
            Number(r.jumlah_daftar) > 1 ? h("span", { class: "badge warn", title: "Mahasiswa ini mengisi form lebih dari sekali; yang terbaru yang diproses", text: `daftar ${r.jumlah_daftar}×` }) : null),
          h("td", { class: "small judul-sel" }, potongTeks(r.judul, 140) || "—",
            r.judul_artikel ? h("div", { class: "hint", text: (r.publikasi_form && r.publikasi_form["2"] ? "Artikel 1: " : "Artikel: ") + potongTeks(r.judul_artikel, 120) }) : null,
            infoJalurForm(r),
            r.link_berkas ? h("div", null, h("a", { href: r.link_berkas, target: "_blank", rel: "noopener noreferrer", text: tahap === "proposal" ? "Berkas proposal ↗" : `Draf ${J.kecil} ↗` })) : null),
          h("td", null, selPembimbing(r), r.pembimbing2_nama ? h("div", { class: "hint", text: "Pendamping: " + r.pembimbing2_nama }) : null),
          h("td", null, r.ta_id ? h("a", { href: R(`/admin/ta/${r.ta_id}`), title: "Buka data" }, badgeStatusTA(r.ta_status)) : h("span", { class: "muted small", text: "belum ada" })),
          h("td", null, r.status === "baru" ? h("span", { class: "badge " + kls, text: teks })
            : [h("span", { class: "badge " + kls, text: r.status === "diproses" ? "Diproses" : "Diabaikan" }), r.hasil ? h("div", { class: "hint", style: { maxWidth: "340px" }, text: r.hasil }) : null]));
      }) : [h("tr", null, h("td", { colspan: 7, class: "muted", style: { textAlign: "center", padding: "24px" },
        text: fs.status === "baru" ? "Kotak masuk kosong. Pendaftaran baru muncul di sini (otomatis dari Google Form atau unggah CSV di bawah)." : "Tidak ada data." }))]));
      pagerBox.replaceChildren(pager(data.length, fs, isiTabel));
      segarTombol();
    }
    cbSemua.addEventListener("change", () => { potong(saring(), fs).forEach((r) => cbSemua.checked ? pilih.add(r.id) : pilih.delete(r.id)); isiTabel(); });

    async function proses() {
      const ids = [...pilih];
      const target = rows.filter((r) => pilih.has(r.id));
      const buat = target.filter((r) => !r.ta_id).length;
      const ok = await dialog({ title: `Proses ${ids.length} pendaftaran?`, ok: "Proses",
        body: tahap === "proposal"
          ? `${buat} data ${J.kecil} baru akan dibuat (status Seminar Proposal); yang sudah ada diperbarui bila masih tahap awal. Setelah itu atur jadwal & penguji di Jadwal Seminar.`
          : `Data ${J.kecil} yang sama diperbarui menjadi ${TAHAP.akhir} (judul${JENIS === "tesis" ? ", judul artikel naskah publikasi" : ", naskah, pembimbing pendamping"}). ${buat ? buat + " mahasiswa belum punya data dan akan dibuat baru." : ""}` });
      if (!ok) return;
      try {
        btnProses.disabled = true;
        const p_ubah = {};
        ids.forEach((id) => { if (ubahan[id]) p_ubah[id] = ubahan[id]; });
        const res = await q(SP().rpc("ta_proses_pendaftaran", { p_ids: ids, p_ubah }));
        const hit = (a) => res.filter((x) => x.aksi === a).length;
        const galat = res.filter((x) => x.aksi === "galat");
        hasilBox.replaceChildren(h("div", { class: "card", style: { marginTop: "16px" } },
          h("h2", { text: "Hasil proses" }),
          h("div", { class: "stats" }, [["dibuat", "Dibuat"], ["diperbarui", "Diperbarui"], ["sudah", "Sudah ada"], ["galat", "Gagal"]]
            .map(([k, t]) => h("div", { class: "stat" + (k === "galat" && galat.length ? " warn" : "") }, h("b", { text: hit(k) }), h("span", { text: t })))),
          galat.length ? h("div", { class: "notice bad", style: { flexDirection: "column" } }, h("b", { text: "Belum bisa diproses (tetap di kotak masuk):" }),
            h("ul", null, galat.map((g) => h("li", { text: `${g.nama || g.nim}: ${g.pesan}` })))) : null,
          h("ul", { class: "small", style: { margin: "10px 0 0", paddingLeft: "18px" } }, res.filter((x) => x.aksi !== "galat").map((x) =>
            h("li", null, h("b", { text: x.nama || x.nim }), ` — ${x.pesan}${(x.catatan || []).length ? " (" + x.catatan.join("; ") + ")" : ""}`))),
          h("div", { class: "actions", style: { marginTop: "12px" } },
            h("a", { class: "btn btn-primary", href: R(`/admin/jadwal?tahap=${tahap}`), text: `Atur jadwal ${NAMA_TAHAP[tahap].toLowerCase()} →` }))));
        toast(`${hit("dibuat") + hit("diperbarui") + hit("sudah")} pendaftaran diproses${galat.length ? `, ${galat.length} gagal` : ""}.`, galat.length ? "bad" : "ok");
        await muatUlang();
      } catch (e) { toast(pesanError(e), "bad"); segarTombol(); }
    }
    async function tandai(status) {
      const ids = [...pilih];
      let alasan = null;
      if (status === "diabaikan") {
        alasan = await dialog({ title: `Abaikan ${ids.length} pendaftaran?`, ok: "Abaikan",
          body: `Pendaftaran keluar dari kotak masuk tanpa mengubah data ${J.kecil} (mis. data uji, salah form, atau sudah diinput manual). Bisa dikembalikan lewat tab Diabaikan.`,
          input: { label: "Alasan (opsional)", placeholder: "mis. respons uji coba" } });
        if (alasan === false) return;
      }
      try {
        const n = await q(SP().rpc("ta_tandai_pendaftaran", { p_ids: ids, p_status: status, p_alasan: alasan || null }));
        toast(`${n} pendaftaran ${status === "baru" ? "dikembalikan ke kotak masuk" : "diabaikan"}.`, "ok");
        await muatUlang();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function muatUlang() {
      const baru = await q(SP().from("v_pendaftaran").select("*").eq("jenis", JENIS).eq("tahap", tahap).order("waktu", { ascending: false }).limit(5000));
      rows.splice(0, rows.length, ...baru);
      pilih.clear();
      Object.keys(ubahan).forEach((k) => delete ubahan[k]);
      const nb = rows.filter((r) => r.status === "baru").length;
      nBaru[tahap] = nb;
      tabTahap.querySelector(`[data-t="${tahap}"] .count`).textContent = nb;
      chips.forEach((c) => { const n = c.dataset.s === "semua" ? rows.length : rows.filter((r) => r.status === c.dataset.s).length; c.querySelector(".count").textContent = n; });
      isiTabel();
    }

    // --- tab & penyaring
    const tabTahap = h("div", { class: "tabs", role: "tablist" }, ["proposal", "akhir"].map((t) =>
      h("a", { href: R(`/admin/pendaftaran?tahap=${t}`), class: t === tahap ? "active" : "", dataset: { t } }, NAMA_TAHAP[t],
        h("span", { class: "count" + (nBaru[t] ? " warn" : ""), text: nBaru[t] || 0 }))));
    const chips = [["baru", "Kotak masuk"], ["diproses", "Sudah diproses"], ["diabaikan", "Diabaikan"], ["semua", "Semua"]].map(([k, t]) =>
      h("button", { type: "button", class: "chip" + (fs.status === k ? " active" : ""), dataset: { s: k },
        on: { click: () => { fs.status = k; fs.page = 1; pilih.clear(); chips.forEach((c) => c.classList.toggle("active", c.dataset.s === k)); isiTabel(); } } },
        t, h("span", { class: "count", text: k === "semua" ? rows.length : rows.filter((r) => r.status === k).length })));
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, judul, pembimbing…", value: fs.cari,
      on: { input: (e) => { fs.cari = e.target.value; fs.page = 1; isiTabel(); } } });

    // --- sumber data: webhook + unggah CSV
    const kartuSumber = blokSumberPendaftaran(tahap, token, rows, muatUlang);

    tampil(
      kembali(R("/admin"), "Kembali ke daftar"),
      kepala(`${J.nama} · Admin`, "Pendaftaran Seminar (Google Form)",
        `Respons Google Form masuk ke kotak ini — otomatis lewat Apps Script atau unggah CSV/tempel dari spreadsheet. Proses untuk membuat/memperbarui data ${J.kecil}${J.formTunggal ? ` (pendaftaran ${TAHAP.akhir.toLowerCase()} memperbarui data proposal yang sama)` : ""}; berkas tetap di Google Drive.`,
        h("a", { class: "btn btn-outline", href: R(`/admin/jadwal?tahap=${tahap}`), text: J.jadwalPerMahasiswa ? "Jadwal seminar →" : "Jadwal seminar (massal) →" })),
      tabTahap,
      h("div", { class: "chips" }, chips),
      h("div", { class: "toolbar" }, cari, info, btnSiap),
      h("div", { class: "table-wrap" }, h("table", { class: "data tabel-pendaftaran" },
        h("thead", null, h("tr", null, h("th", null, cbSemua), ...["Waktu daftar", "Mahasiswa", tahap === "proposal" ? "Judul proposal" : `Judul ${J.kecil}`, "Pembimbing", "Di SIPINTAS", "Tindakan"].map((t) => h("th", { text: t })))),
        tbody)),
      pagerBox,
      h("div", { class: "actions end sticky-aksi" }, btnKembalikan, btnAbaikan, btnProses),
      hasilBox,
      kartuSumber);
    isiTabel();
  }

  /** Kartu "Tambah respons": webhook Apps Script (token) + unggah CSV / tempel. */
  function blokSumberPendaftaran(tahap, token, rows, setelah) {
    const NAMA_TAHAP = { proposal: TAHAP.proposal.toLowerCase(), akhir: TAHAP.akhir.toLowerCase() };
    const satuForm = !!J.formTunggal;
    // ---- webhook
    const tokenInfo = token && token.ada
      ? h("span", null, h("span", { class: "badge ok", text: "Token aktif" }), " ",
          h("span", { class: "muted small", text: `dibuat ${tglJamWIB(token.dibuat_at)} oleh ${token.dibuat_oleh || "—"}${token.terakhir_at ? " · respons terakhir masuk " + tglJamWIB(token.terakhir_at) : " · belum ada respons masuk lewat webhook"}` }))
      : h("span", { class: "badge warn", text: "Belum ada token" });
    const tokenBox = h("div");
    async function buatToken() {
      const ok = await dialog({ title: token && token.ada ? "Buat token baru?" : "Buat token webhook?", ok: "Buat token", danger: !!(token && token.ada),
        body: token && token.ada ? `Token lama langsung tidak berlaku. Perbarui Script property SIPINTAS_TOKEN di ${satuForm ? "spreadsheet respons form pendaftaran" : "KEDUA spreadsheet respons (proposal & seminar akhir)"}.`
          : "Token dipakai Google Apps Script di spreadsheet respons untuk mengirim pendaftaran ke SIPINTAS. Token hanya bisa menambah respons ke kotak masuk." });
      if (!ok) return;
      try {
        const tok = await q(SP().rpc("ta_buat_token_gform", { p_jenis: JENIS }));
        const inp = h("input", { class: "input", readOnly: true, value: tok, "aria-label": "Token" });
        tokenBox.replaceChildren(h("div", { class: "notice warn", style: { flexDirection: "column", alignItems: "stretch" } },
          h("b", { text: "Salin token ini sekarang — tidak akan ditampilkan lagi." }), inp,
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Salin", on: { click: async () => { try { await navigator.clipboard.writeText(tok); toast("Token disalin.", "ok"); } catch (_) { inp.select(); } } } })));
        inp.select();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    // ---- CSV
    const terakhir = rows.length ? rows.reduce((m, r) => (r.waktu > m ? r.waktu : m), rows[0].waktu) : null;
    const awal = terakhir ? terakhir.slice(0, 10) : tglLokal(Date.now() - 60 * 864e5);
    const fSejak = h("input", { class: "input", type: "date", value: awal, "aria-label": "Hanya respons sejak" });
    const fFile = h("input", { class: "input", type: "file", accept: ".csv,.tsv,.txt,text/csv", "aria-label": "File CSV" });
    const fTeks = h("textarea", { class: "input", rows: 5, "aria-label": "Tempel isi CSV",
      placeholder: "Tempel dari Google Sheets (Ctrl+A, Ctrl+C di tab respons, lalu Ctrl+V di sini) — baris judul ikut disalin." });
    const hasil = h("div");
    let siapKirim = null;
    const btnPeriksa = h("button", { class: "btn btn-outline", type: "button", text: "Periksa", on: { click: () => periksa() } });
    const btnKirim = h("button", { class: "btn btn-primary", type: "button", text: "Masukkan ke kotak masuk", disabled: true, on: { click: () => kirim() } });
    const reset = () => { siapKirim = null; btnKirim.disabled = true; };
    [fFile, fTeks, fSejak].forEach((x) => x.addEventListener("input", reset));
    fFile.addEventListener("change", () => { reset(); if (fFile.files.length) fTeks.value = ""; });

    async function periksa() {
      try {
        const teks = fFile.files && fFile.files[0] ? await fFile.files[0].text() : fTeks.value;
        if (!teks.trim()) throw new Error("Pilih file CSV atau tempel isinya terlebih dahulu.");
        const { rows: rr } = uraiCsvTA(teks);
        const iJudul = rr.findIndex((r) => r.some((c) => /^nim\b/i.test(String(c).trim())));
        if (iJudul < 0) throw new Error("Baris judul dengan kolom “NIM” tidak ditemukan.");
        const peta = petaKolomPendaftaran(rr[iJudul], tahap);
        if (peta.nim < 0) throw new Error("Kolom NIM tidak ditemukan.");
        // satu form untuk dua tahap (tesis): "Proposal Tesis" → proposal, "Tesis"/"Seminar Tesis" → akhir
        const pilahTahap = !!J.formTunggal && peta.daftar >= 0;
        const tahapDari = (v) => { const x = String(v || "").toLowerCase(); return !x ? null : /proposal/.test(x) ? "proposal" : /tesis|skripsi|akhir|hasil|pendadaran|disertasi/.test(x) ? "akhir" : null; };
        const sejak = fSejak.value ? new Date(fSejak.value + "T00:00:00+07:00").getTime() : 0;
        const hariIni = tglLokal() + "T00:00:00+07:00";
        const ambil = (r, i) => (i >= 0 ? String(r[i] ?? "").trim() : "");
        let lama = 0, tanpaWaktu = 0, kosong = 0, tanpaTahap = 0;
        const data = [];
        rr.slice(iJudul + 1).forEach((r, j) => {
          const nim = ambil(r, peta.nim);
          if (!nim) { kosong++; return; }
          let waktu = peta.waktu >= 0 ? waktuIsoWIB(ambil(r, peta.waktu)) : null;
          if (!waktu) { tanpaWaktu++; waktu = hariIni; }
          if (new Date(waktu).getTime() < sejak) { lama++; return; }
          const tp = pilahTahap ? tahapDari(ambil(r, peta.daftar)) : tahap;
          if (!tp) { tanpaTahap++; return; }
          const judul = J.formTunggal ? (tp === "proposal" ? ambil(r, peta.judul_proposal) : ambil(r, peta.judul_akhir)) || ambil(r, peta.judul)
            : ambil(r, peta.judul_lama);                                    // skripsi: perilaku lama (kolom "Judul…" pertama)
          const lab = ambil(r, peta.lab), ket = ambil(r, peta.keterangan);
          data.push({ tahap: tp, baris: iJudul + j + 2, waktu, nim, nama: ambil(r, peta.nama), email: ambil(r, peta.email), judul,
            judul_artikel: tp === "akhir" ? ambil(r, peta.judul_artikel) : "",
            judul_artikel2: tp === "akhir" ? ambil(r, peta.judul_artikel2) : "",
            jalur_mahasiswa: ambil(r, peta.jalur_mahasiswa),
            jalur_publikasi1: ambil(r, peta.jalur_publikasi1), status_publikasi1: ambil(r, peta.status_publikasi1), nama_publikasi1: ambil(r, peta.nama_publikasi1),
            jalur_publikasi2: ambil(r, peta.jalur_publikasi2), status_publikasi2: ambil(r, peta.status_publikasi2), nama_publikasi2: ambil(r, peta.nama_publikasi2),
            judul_en: ambil(r, peta.judul_en), pembimbing: ambil(r, peta.pembimbing) || ambil(r, peta.pembimbing_cadangan), pembimbing2: ambil(r, peta.pembimbing2),
            link_berkas: ambil(r, peta.link_berkas), link_berkas2: ambil(r, peta.link_berkas2),
            keterangan: [lab && "Lab/KBK: " + lab, ket].filter(Boolean).join(" · ") });
        });
        const dikenal = Object.entries(peta).filter(([k, i]) => i >= 0 && !["pembimbing_cadangan", "judul_lama"].includes(k)).map(([k]) => k);
        siapKirim = data;
        const perTahap = pilahTahap ? ["proposal", "akhir"].map((t) => `${TAHAP[t]} ${data.filter((d) => d.tahap === t).length}`).join(" · ") : "";
        hasil.replaceChildren(h("div", { class: "notice " + (data.length ? "info" : "warn"), style: { flexDirection: "column", alignItems: "flex-start" } },
          h("b", { text: `${data.length} respons siap dimasukkan` + (perTahap ? ` (${perTahap})` : "") + (lama ? ` · ${lama} respons sebelum ${tgl(fSejak.value)} dilewati` : "") }),
          tanpaTahap ? h("span", { class: "small", text: `${tanpaTahap} baris tanpa pilihan “Daftar Seminar” dilewati.` }) : null,
          h("span", { class: "small", text: `Kolom dikenali: ${dikenal.join(", ")}` + (tanpaWaktu ? ` · ${tanpaWaktu} baris tanpa timestamp memakai tanggal hari ini` : "") + (kosong ? ` · ${kosong} baris tanpa NIM dilewati` : "") }),
          h("span", { class: "small", text: "Respons yang sudah pernah masuk otomatis dilewati (dicocokkan dari NIM + timestamp)." })));
        btnKirim.disabled = !data.length;
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function kirim() {
      if (!siapKirim) return;
      try {
        btnKirim.disabled = btnPeriksa.disabled = true;
        let baru = 0, ganda = 0; const galat = [];
        for (const tp of ["proposal", "akhir"]) {
          const bagian = siapKirim.filter((d) => d.tahap === tp);
          for (let i = 0; i < bagian.length; i += 1000) {
            const res = await q(SP().rpc("ta_impor_pendaftaran", { p_jenis: JENIS, p_tahap: tp, p_baris: bagian.slice(i, i + 1000) }));
            baru += res.baru; ganda += res.ganda; galat.push(...res.galat);
          }
        }
        hasil.replaceChildren(h("div", { class: "notice " + (galat.length ? "warn" : "ok"), style: { flexDirection: "column", alignItems: "flex-start" } },
          h("b", { text: `${baru} respons baru masuk kotak masuk · ${ganda} sudah ada sebelumnya` }),
          galat.length ? h("ul", { class: "small" }, galat.slice(0, 30).map((g) => h("li", { text: `baris ${g.baris}: ${g.pesan}` }))) : null));
        toast(`${baru} respons baru masuk.`, "ok");
        siapKirim = null; fFile.value = ""; fTeks.value = "";
        await setelah();
      } catch (e) { toast(pesanError(e), "bad"); }
      finally { btnPeriksa.disabled = false; }
    }

    return h("div", { class: "grid grid-2 sumber-pendaftaran" },
      h("div", { class: "card" },
        h("div", { class: "split" }, h("div", null, h("h2", { style: { marginBottom: "2px" }, text: "Otomatis dari Google Form" }), tokenInfo),
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: token && token.ada ? "Buat token baru" : "Buat token", on: { click: buatToken } })),
        tokenBox,
        h("ol", { class: "small langkah" },
          h("li", null, "Buka spreadsheet respons form ", h("b", { text: satuForm ? `pendaftaran ${NAMA_TAHAP.proposal} & ${NAMA_TAHAP.akhir}` : NAMA_TAHAP[tahap] }), " → Extensions → Apps Script; tempel isi script (tombol di bawah)."),
          h("li", null, "Project Settings → Script properties: ", h("code", { text: "SUPABASE_URL" }), ", ", h("code", { text: "SUPABASE_KEY" }), " (publishable key), ",
            h("code", { text: "SIPINTAS_TOKEN" }), ", ", h("code", { text: `JENIS = ${JENIS}` }), ", ", h("code", { text: `TAHAP = ${satuForm ? "otomatis" : tahap}` }), "."),
          h("li", null, "Triggers → Add trigger → ", h("code", { text: "kirimRespon" }), " · From spreadsheet · On form submit."),
          h("li", null, "Sekali saja: jalankan ", h("code", { text: "kirimSejak" }), " (ubah tanggal di dalamnya) untuk respons yang sudah ada.")),
        h("p", { class: "muted small", text: satuForm
          ? `TAHAP = otomatis: kolom “Daftar Seminar” menentukan tahap (Proposal Tesis → ${NAMA_TAHAP.proposal}; Tesis → ${NAMA_TAHAP.akhir}). Respons masuk ke tab yang sesuai.`
          : "Lakukan hal yang sama di spreadsheet form yang satunya dengan TAHAP berbeda. Token yang sama untuk keduanya." }),
        h("a", { class: "btn btn-outline btn-sm", href: "assets/template/sipintas_pendaftaran_gform.gs", download: "sipintas_pendaftaran_gform.gs", text: "Unduh script Apps Script" })),
      h("div", { class: "card" },
        h("h2", { text: "Unggah CSV / tempel dari spreadsheet" }),
        h("p", { class: "small" }, "Google Sheets → File → Download → CSV, atau salin langsung. Kolom form dikenali otomatis; bisa juga template sederhana ",
          h("code", { text: satuForm ? `waktu, daftar_seminar, nim, nama, email, dosen_pembimbing, judul_${J.kecil}, judul_artikel, jalur_mahasiswa, jalur_publikasi1, status_publikasi1, nama_publikasi1, jalur_publikasi2, status_publikasi2, nama_publikasi2, judul_artikel2` : `waktu, nim, nama, email, dosen_pembimbing, judul_${J.kecil}` }),
          satuForm ? ` (waktu & daftar_seminar opsional — tanpa daftar_seminar semua baris masuk tab ${TAHAP[tahap]}; dosen_pembimbing boleh kode 3 huruf, mis. TAD).` : "."),
        h("div", { class: "form-grid" },
          h("div", { class: "field" }, h("label", { text: "Hanya respons sejak" }), fSejak,
            h("span", { class: "hint", text: rows.length ? "Default: tanggal respons terakhir di kotak masuk." : "Form berisi data sejak bertahun-tahun lalu — ambil yang baru saja." })),
          h("div", { class: "field" }, h("label", { text: "File CSV" }), fFile),
          h("div", { class: "field span-all" }, h("label", { text: "…atau tempel" }), fTeks)),
        h("div", { class: "actions", style: { marginTop: "10px" } },
          h("a", { class: "btn btn-ghost btn-sm", href: "assets/template/" + (J.templatePendaftaran || "pendaftaran_skripsi.csv"), download: "template_" + (J.templatePendaftaran || "pendaftaran_skripsi.csv"), text: "Unduh template" }),
          h("span", { style: { flex: 1 } }), btnPeriksa, btnKirim),
        hasil));
  }

  /* ================================================================ ADMIN — JADWAL SEMINAR (MASSAL) */
  async function viewAdminJadwal(params) {
    if (!isAdmin) return halamanError("Tidak diizinkan", `Halaman ini khusus admin SIPINTAS ${J.kecil}.`);
    if (!J.pendaftaran) return halamanError("Belum tersedia", `Jadwal massal belum diaktifkan untuk ${J.kecil}.`);
    const tahap = params.get("tahap") === "akhir" ? "akhir" : "proposal";
    memuat();
    const [semua, dosen, pt] = await Promise.all([
      q(SP().from("v_ta").select("id,nim,nama,status,judul_proposal,judul_akhir,pembimbing,pembimbing_id,pembimbing2_id,proposal_id,proposal_tanggal,proposal_status,proposal_dikunci,akhir_id,akhir_tanggal,akhir_status,akhir_dikunci,updated_at")
        .eq("jenis", JENIS).in("status", ["seminar_proposal", "seminar_akhir"])),
      dosenList(),
      Promise.resolve(peranTahap(tahap)),
    ]);
    const pilihan = pt.filter((p) => !p.dari_pembimbing).map((p) => ({ peran: p.peran, label: p.label }));  // Penguji 1 & 2
    const slotPb = pt.find((p) => p.dari_pembimbing);
    const kandidat = semua.filter((t) => t.status === "seminar_" + tahap);
    const idUjian = kandidat.map((t) => t[tahap + "_id"]).filter(Boolean);
    const perMhs = !!J.jadwalPerMahasiswa;          // tesis: tanggal/jam/ruang per mahasiswa (bukan per sesi)
    const [pgLama, ujLama] = idUjian.length ? await Promise.all([
      q(SP().from("v_penguji").select("ujian_id,peran,orang_id").in("ujian_id", idUjian)),
      perMhs ? q(SP().from("ujian").select("id,tanggal,jam_mulai,jam_selesai,ruang").in("id", idUjian)) : Promise.resolve([])]) : [[], []];
    const ujBy = Object.fromEntries(ujLama.map((u) => [u.id, u]));
    const pgBy = {};
    pgLama.forEach((g) => { (pgBy[g.ujian_id] ||= {})[g.peran] = g.orang_id; });
    kandidat.forEach((t) => {
      const uid = t[tahap + "_id"];
      t._terjadwal = !!(uid && t[tahap + "_tanggal"]);
      t._terkunci = !!(uid && (t[tahap + "_dikunci"] || t[tahap + "_status"] === "selesai"));
      t._pg = { ...(pgBy[uid] || {}) };
      const u = ujBy[uid] || {};
      t._jd = { tanggal: u.tanggal || "", jam_mulai: jam(u.jam_mulai) || "", jam_selesai: jam(u.jam_selesai) || "", ruang: u.ruang || "" };
    });
    const fj = st("jadwal_" + tahap, { semua: false, cari: "" });
    const pilih = new Set();
    const isian = {};                       // id → { penguji1, penguji2 } (+ tanggal, jam_mulai, jam_selesai, ruang bila per mahasiswa)

    const fTgl = h("input", { class: "input", type: "date", "aria-label": "Tanggal" });
    const fMulai = h("input", { class: "input", type: "time", value: J.jadwalPerMahasiswa ? "" : "08:00", "aria-label": "Jam mulai" });
    const fSelesai = h("input", { class: "input", type: "time", value: J.jadwalPerMahasiswa ? "" : tahap === "proposal" ? "12:00" : "10:00", "aria-label": "Jam selesai" });
    const fRuang = h("input", { class: "input", list: "daftarRuangMassal", placeholder: "Pilih / ketik ruang", "aria-label": "Ruang" });
    const fDef = pilihan.map((p) => { const s = pilihDosen(dosen, null, `— ${p.label} —`); s.setAttribute("aria-label", p.label + " (semua)"); return s; });
    const btnTerapkan = h("button", { class: "btn btn-outline btn-sm", type: "button", text: perMhs ? "Isi ke semua yang dipilih" : "Isi penguji ke semua yang dipilih", on: { click: () => {
      if (!pilih.size) return toast("Pilih mahasiswa terlebih dahulu.", "bad");
      pilih.forEach((id) => {
        pilihan.forEach((p, i) => { if (fDef[i].value) (isian[id] ||= {})[p.peran] = fDef[i].value; });
        if (perMhs) [["tanggal", fTgl], ["jam_mulai", fMulai], ["jam_selesai", fSelesai], ["ruang", fRuang]].forEach(([k, f]) => { if (f.value.trim()) (isian[id] ||= {})[k] = f.value.trim(); });
      });
      isiTabel(); } } });

    const tbody = h("tbody"), info = h("span", { class: "muted small" }), hasil = h("div");
    const cbSemua = h("input", { type: "checkbox", "aria-label": "Pilih semua" });
    const btnPeriksa = h("button", { class: "btn btn-outline", type: "button", text: "Periksa", on: { click: () => simpan(false) } });
    const btnSimpan = h("button", { class: "btn btn-primary", type: "button", disabled: true, on: { click: () => simpan(true) } });
    const peringatan = h("div");
    const tampilkan = () => kandidat.filter((t) => (fj.semua || !t._terjadwal) && !t._terkunci
      && (!fj.cari || [t.nama, t.nim, t.pembimbing].some((x) => String(x || "").toLowerCase().includes(fj.cari.toLowerCase()))));
    function segar() {
      const n = pilih.size;
      btnSimpan.textContent = n ? `Simpan jadwal ${n} mahasiswa` : "Simpan jadwal";
      btnSimpan.disabled = !n;
      peringatan.replaceChildren(!perMhs && tahap === "proposal" && n > 0 && n < 6
        ? h("div", { class: "notice warn small", text: `Baru ${n} mahasiswa dipilih. Seminar proposal biasanya minimal 6 mahasiswa per sesi (tetap bisa disimpan).` }) : "");
    }
    function isiTabel() {
      const data = tampilkan();
      info.textContent = `${data.length} mahasiswa ${fj.semua ? "" : "belum terjadwal"}`;
      cbSemua.checked = data.length > 0 && data.every((t) => pilih.has(t.id));
      tbody.replaceChildren(...(data.length ? data.map((t) => {
        const cb = h("input", { type: "checkbox", checked: pilih.has(t.id), "aria-label": "Pilih " + t.nama,
          on: { change: () => { cb.checked ? pilih.add(t.id) : pilih.delete(t.id); segar(); } } });
        const kecuali = [t.pembimbing_id, t.pembimbing2_id].filter(Boolean);
        const sel = pilihan.map((p) => {
          const nilai = (isian[t.id] || {})[p.peran] || t._pg[p.peran] || null;
          const s = pilihDosen(dosen, nilai, "— pilih —", kecuali);
          s.classList.add("input-sm"); s.setAttribute("aria-label", `${p.label} untuk ${t.nama}`);
          s.addEventListener("change", () => { (isian[t.id] ||= {})[p.peran] = s.value || null; if (s.value && !pilih.has(t.id)) { pilih.add(t.id); cb.checked = true; segar(); } });
          return h("td", null, s);
        });
        const nilaiJd = (k) => (isian[t.id] || {})[k] ?? t._jd[k] ?? "";
        const inpJd = (k, atr) => {
          const el = h("input", { class: "input input-sm", value: nilaiJd(k), "aria-label": `${atr.label} untuk ${t.nama}`, ...atr.attr });
          el.addEventListener("change", () => { (isian[t.id] ||= {})[k] = el.value.trim(); if (!pilih.has(t.id)) { pilih.add(t.id); cb.checked = true; segar(); } });
          return el;
        };
        const kolJadwal = perMhs ? [
          h("td", null, inpJd("tanggal", { label: "Tanggal", attr: { type: "date", style: { minWidth: "0", width: "10.5em" } } })),
          h("td", { class: "nowrap" }, inpJd("jam_mulai", { label: "Jam mulai", attr: { type: "time", style: { width: "8.6em", minWidth: "0" } } }), " – ",
            inpJd("jam_selesai", { label: "Jam selesai", attr: { type: "time", style: { width: "8.6em", minWidth: "0" } } })),
          h("td", null, inpJd("ruang", { label: "Ruang", attr: { list: "daftarRuangMassal", placeholder: "Ruang", style: { minWidth: "10em" } } }))]
          : [h("td", { class: "small nowrap", text: t._terjadwal ? tgl(t[tahap + "_tanggal"]) : "belum" })];
        return h("tr", null, h("td", null, cb),
          h("td", { class: "nowrap small", text: t.nim }),
          h("td", { style: perMhs ? { minWidth: "200px" } : null }, h("div", { style: { fontWeight: 700 }, text: t.nama }),
            h("div", { class: "small muted", title: (tahap === "proposal" ? t.judul_proposal : t.judul_akhir || t.judul_proposal) || "",
              text: (() => { const j = String((tahap === "proposal" ? t.judul_proposal : t.judul_akhir || t.judul_proposal) || ""); const n = perMhs ? 70 : 110; return j.length > n ? j.slice(0, n - 1) + "…" : j; })() })),
          h("td", { class: "small", text: t.pembimbing || "— belum ada —" }),
          ...kolJadwal,
          ...sel);
      }) : [h("tr", null, h("td", { colspan: (perMhs ? 7 : 5) + pilihan.length, class: "muted", style: { textAlign: "center", padding: "24px" },
        text: `Tidak ada mahasiswa berstatus ${STATUS_TA["seminar_" + tahap]} yang ${fj.semua ? "bisa dijadwalkan" : "belum terjadwal"}.` }))]));
      segar();
    }
    cbSemua.addEventListener("change", () => { tampilkan().forEach((t) => cbSemua.checked ? pilih.add(t.id) : pilih.delete(t.id)); isiTabel(); });

    async function simpan(sungguh) {
      if (!pilih.size) return toast("Pilih mahasiswa terlebih dahulu.", "bad");
      if (!perMhs && !fTgl.value) { fTgl.focus(); return toast("Isi tanggal seminar.", "bad"); }
      const jd = (id, k, f) => { const t = kandidat.find((x) => x.id === id); return perMhs ? ((isian[id] || {})[k] ?? t._jd[k] ?? "") || f.value.trim() : f.value.trim(); };
      const baris = [...pilih].map((id) => {
        const t = kandidat.find((x) => x.id === id);
        const penguji = {};
        pilihan.forEach((p) => { const v = (isian[id] || {})[p.peran] || t._pg[p.peran]; if (v) penguji[p.peran] = v; });
        return { tugas_akhir_id: id, tanggal: jd(id, "tanggal", fTgl) || null, jam_mulai: jd(id, "jam_mulai", fMulai) || null,
          jam_selesai: jd(id, "jam_selesai", fSelesai) || null, ruang: jd(id, "ruang", fRuang) || null, penguji };
      });
      const tanpaTgl = baris.filter((b) => !b.tanggal);
      if (tanpaTgl.length) return toast(`Isi tanggal untuk ${tanpaTgl.length} mahasiswa terpilih.`, "bad");
      const ringkasJadwal = perMhs
        ? (baris.length === 1 ? `${tgl(baris[0].tanggal)}${baris[0].jam_mulai ? ", " + baris[0].jam_mulai + (baris[0].jam_selesai ? "–" + baris[0].jam_selesai : "") + " WIB" : ""}${baris[0].ruang ? " · " + baris[0].ruang : ""}` : "jadwal masing-masing")
        : `${tgl(fTgl.value)}${fMulai.value ? ", " + fMulai.value + (fSelesai.value ? "–" + fSelesai.value : "") + " WIB" : ""}${fRuang.value ? " · " + fRuang.value : ""}`;
      if (sungguh && !(await dialog({ title: `Simpan jadwal ${baris.length} mahasiswa?`, ok: "Simpan jadwal",
        body: `${STATUS_TA["seminar_" + tahap]} ${ringkasJadwal}. ${slotPb ? slotPb.label + " otomatis = pembimbing masing-masing." : ""}${JENIS === "tesis" && tahap === "akhir" ? " Ujian naskah publikasi dibuat otomatis dengan jadwal & tim yang sama." : ""} Kartu penilaian langsung muncul di akun penguji.` }))) return;
      try {
        btnPeriksa.disabled = btnSimpan.disabled = true;
        const res = await q(SP().rpc("jadwal_batch", { p_jenis: JENIS, p_tahap: tahap, p_baris: baris, p_simpan: sungguh }));
        const nama = (i) => (kandidat.find((x) => x.id === baris[i - 1].tugas_akhir_id) || {}).nama || `baris ${i}`;
        hasil.replaceChildren(res.galat.length
          ? h("div", { class: "notice bad", style: { flexDirection: "column", alignItems: "flex-start" } }, h("b", { text: `${res.galat.length} perlu diperbaiki — belum ada yang disimpan:` }),
              h("ul", null, res.galat.map((g) => h("li", { text: `${g.nama || nama(g.baris)}: ${g.pesan}` }))))
          : res.disimpan
            ? h("div", { class: "notice ok", text: `Jadwal tersimpan: ${res.baru} baru, ${res.ubah} diperbarui.` })
            : h("div", { class: "notice ok", text: `Tidak ada masalah (${res.baru} jadwal baru, ${res.ubah} diperbarui). Klik “Simpan jadwal”.` }));
        if (res.disimpan) { toast("Jadwal tersimpan.", "ok"); viewAdminJadwal(params); return; }
      } catch (e) { toast(pesanError(e), "bad"); }
      btnPeriksa.disabled = false; segar();
    }
    const cbTampil = h("label", { class: "small", style: { display: "inline-flex", gap: "6px", alignItems: "center" } },
      h("input", { type: "checkbox", checked: fj.semua, on: { change: (e) => { fj.semua = e.target.checked; isiTabel(); } } }), "Tampilkan juga yang sudah terjadwal (ubah jadwal)");
    const cari = h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, pembimbing…", value: fj.cari,
      on: { input: (e) => { fj.cari = e.target.value; isiTabel(); } } });

    tampil(
      kembali(R("/admin"), "Kembali ke daftar"),
      kepala(`${J.nama} · Admin`, perMhs ? "Jadwal Seminar" : "Jadwal Seminar (massal)",
        perMhs ? `${TAHAP[tahap]} dijadwalkan per mahasiswa: isi tanggal, jam, ruang, dan penguji di baris masing-masing (isian bawaan di atas bisa disalin ke beberapa mahasiswa sekaligus).`
          : tahap === "proposal" ? "Seminar proposal dilaksanakan per sesi (biasanya ≥ 6 mahasiswa): atur tanggal, ruang, dan penguji sekaligus."
          : "Pilih satu atau beberapa mahasiswa seminar akhir, lalu atur jadwal & penguji.",
        h("a", { class: "btn btn-outline", href: R(`/admin/pendaftaran?tahap=${tahap}`), text: "← Pendaftaran" })),
      h("div", { class: "tabs", role: "tablist" }, ["proposal", "akhir"].map((t) =>
        h("a", { href: R(`/admin/jadwal?tahap=${t}`), class: t === tahap ? "active" : "" }, TAHAP[t],
          h("span", { class: "count", text: semua.filter((x) => x.status === "seminar_" + t && !(x[t + "_id"] && x[t + "_tanggal"])).length })))),
      h("div", { class: "card" },
        h("h2", { text: perMhs ? "1. Isian bawaan (opsional)" : "1. Sesi" }),
        h("div", { class: "form-grid" },
          h("div", { class: "field" }, h("label", { text: perMhs ? "Tanggal" : "Tanggal *" }), fTgl),
          h("div", { class: "field" }, h("label", { text: "Ruang" }), fRuang, h("datalist", { id: "daftarRuangMassal" }, RUANG.map((r) => h("option", { value: r })))),
          h("div", { class: "field" }, h("label", { text: "Jam mulai" }), fMulai),
          h("div", { class: "field" }, h("label", { text: "Jam selesai" }), fSelesai),
          ...pilihan.map((p, i) => h("div", { class: "field" }, h("label", { text: p.label + (perMhs ? " (opsional)" : " (untuk semua, opsional)") }), fDef[i]))),
        h("div", { class: "actions", style: { marginTop: "10px" } }, btnTerapkan,
          slotPb ? h("span", { class: "muted small", text: `${slotPb.label} otomatis diisi pembimbing masing-masing.` }) : null)),
      h("div", { class: "card" },
        h("h2", { text: perMhs ? "2. Pilih mahasiswa, jadwal & penguji" : "2. Pilih mahasiswa & penguji" }),
        h("div", { class: "toolbar" }, cari, cbTampil, info),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, h("th", null, cbSemua), h("th", { text: "NIM" }), h("th", { text: "Mahasiswa" }), h("th", { text: slotPb ? slotPb.label : "Pembimbing" }),
            ...(perMhs ? ["Tanggal", "Jam", "Ruang"] : ["Jadwal saat ini"]).map((x) => h("th", { text: x })), ...pilihan.map((p) => h("th", { text: p.label })))), tbody)),
        peringatan,
        h("div", { class: "actions end", style: { marginTop: "12px" } }, btnPeriksa, btnSimpan),
        hasil));
    isiTabel();
  }

  /** Pilihan dosen; bila `tamu` diberikan, ditambah kelompok penguji/promotor eksternal. */
  function pilihDosen(dosen, nilai, kosong, kecuali = [], tamu = null) {
    const s = h("select", { class: "input" });
    isiPilihan(s, dosen, nilai, kosong, kecuali, tamu);
    return s;
  }
  function isiPilihan(s, dosen, nilai, kosong, kecuali = [], tamu = null) {
    const opsiDosen = dosen.filter((d) => !kecuali.includes(d.orang_id) || d.orang_id === nilai).map((d) =>
      h("option", { value: d.orang_id, selected: d.orang_id === nilai, text: `${d.nama_gelar}${d.kode_dosen ? " (" + d.kode_dosen + ")" : ""}${d.status && d.status !== "Aktif" ? " · " + d.status : ""}` }));
    const kosongEl = h("option", { value: "", text: kosong });
    if (!tamu) { s.replaceChildren(kosongEl, ...opsiDosen); return; }
    const opsiTamu = tamu.filter((g) => (g.aktif && !kecuali.includes(g.orang_id)) || g.orang_id === nilai).map((g) =>
      h("option", { value: g.orang_id, selected: g.orang_id === nilai, text: `${g.nama_gelar}${g.instansi ? " — " + g.instansi : ""}${g.aktif ? "" : " · akses berakhir"}` }));
    s.replaceChildren(kosongEl, h("optgroup", { label: "Dosen Teknik Geodesi" }, opsiDosen),
      opsiTamu.length ? h("optgroup", { label: "Penguji / promotor eksternal" }, opsiTamu) : null);
  }

  /** Isian tanggal mulai bimbingan & tanggal lulus/berhenti (admin detail). */
  function fieldTanggalTA(t) {
    return [h("input", { class: "input", type: "date", value: t.tanggal_mulai || "" }),
      h("input", { class: "input", type: "date", value: t.tanggal_selesai || "" })];
  }
  /** Hanya kolom yang berubah; tanggal selesai dikosongkan bila status kembali berjalan (diatur trigger DB). */
  function nilaiTanggalTA(t, fMulai, fSelesai, status) {
    const o = {};
    if ((fMulai.value || null) !== (t.tanggal_mulai || null) && fMulai.value) o.tanggal_mulai = fMulai.value;
    const akhir = ["selesai", "batal"].includes(status);
    if (akhir && (fSelesai.value || null) !== (t.tanggal_selesai || null)) o.tanggal_selesai = fSelesai.value || null;
    return o;
  }

  /* ================================================================ ADMIN — DETAIL */
  async function viewAdminTA(id) {
    if (!isAdmin) return halamanError("Tidak diizinkan", `Halaman ini khusus admin SIPINTAS ${J.kecil}.`);
    if (JENIS === "disertasi") return viewAdminTADisertasi(id);
    memuat();
    await cekTutupOtomatis();
    const [t, dosen, ujianAll] = await Promise.all([
      q(SP().from("v_ta").select("*").eq("id", id).maybeSingle()),
      dosenList(),
      q(SP().from("ujian").select("*").eq("tugas_akhir_id", id).order("percobaan")),
    ]);
    if (!t || t.jenis !== JENIS) return halamanError("Data tidak ditemukan", `Data ${J.kecil} ini tidak ada atau di luar cakupan admin Anda.`, h("a", { class: "btn btn-primary", href: R("/admin"), text: "Kembali" }));
    const ujianIds = ujianAll.map((u) => u.id);
    const penguji = ujianIds.length ? await q(SP().from("v_penguji").select("*").in("ujian_id", ujianIds)) : [];
    const muatUlang = () => viewAdminTA(id);

    // --- data tugas akhir
    const fStatus = h("select", { class: "input" }, Object.entries(STATUS_TA).map(([k, v]) => h("option", { value: k, text: v, selected: t.status === k })));
    const fPb = pilihDosen(dosen, t.pembimbing_id, "— pilih pembimbing —");
    const fPb2 = pilihDosen(dosen, t.pembimbing2_id, "— tidak ada —");
    const fJP = h("textarea", { class: "input", rows: 2, value: t.judul_proposal || "" });
    const fJA = h("textarea", { class: "input", rows: 2, value: t.judul_akhir || "", placeholder: "Diisi saat " + TAHAP.akhir.toLowerCase() });
    const fLP = h("input", { class: "input", type: "url", value: t.link_proposal || "", placeholder: "https://…" });
    const fLN = h("input", { class: "input", type: "url", value: t.link_naskah || "", placeholder: "https://…" });
    const fCat = h("textarea", { class: "input", rows: 2, value: t.catatan_admin || "", placeholder: "Catatan internal admin (kosongkan bila sudah beres)" });
    const [fMulai, fSelesai] = fieldTanggalTA(t);
    const mbr = duaNaskah(t);       // dua naskah publikasi (MBR jalur prosiding)
    const fProgram = J.programMBR ? h("select", { class: "input" }, Object.entries(LABEL_PROGRAM).map(([k, v]) => h("option", { value: k, text: v, selected: (t.program || "reguler") === k }))) : null;
    const fJalur = J.programMBR ? h("select", { class: "input" }, Object.entries(LABEL_JALUR_MBR).map(([k, v]) => h("option", { value: k, text: v, selected: String(t.jumlah_naskah || 1) === k }))) : null;
    const boxJalur = fJalur ? h("div", { class: "field" }, h("label", { text: "Jalur publikasi MBR" }), fJalur,
      h("span", { class: "hint", text: `Jalur prosiding: dua ${TAHAP.publikasi.toLowerCase()} (rubrik sama), nilai akhir memakai rata-ratanya. Jalur jurnal: satu naskah seperti Reguler.` })) : null;
    if (fProgram) { const tampil = () => { boxJalur.hidden = fProgram.value !== "mbr"; }; fProgram.addEventListener("change", tampil); tampil(); }

    async function simpanTA() {
      for (const [f, n] of [[fLP, "proposal"], [fLN, "naskah"]]) if (f.value.trim() && !/^https:\/\//.test(f.value.trim())) return toast(`Tautan ${n} harus diawali https://`, "bad");
      if (fPb2.value && fPb2.value === fPb.value) return toast("Pembimbing utama dan pendamping tidak boleh orang yang sama.", "bad");
      const progBaru = fProgram ? fProgram.value : t.program || "reguler";
      const nBaru = progBaru === "mbr" && fJalur ? Number(fJalur.value) : 1;
      const gantiProgram = fProgram && (progBaru !== (t.program || "reguler") || nBaru !== Number(t.jumlah_naskah || 1));
      const judulGanti = progBaru === "mbr" ? `${LABEL_PROGRAM.mbr}, jalur ${LABEL_JALUR_MBR[nBaru]}` : LABEL_PROGRAM.reguler;
      if (gantiProgram && !(await dialog({ title: `Ubah menjadi ${judulGanti}?`,
        body: nBaru === 2
          ? `Dinilai dengan dua naskah publikasi (rubrik sama). Nilai akhir = (2 × ${TAHAP.proposal} + 5 × ${TAHAP.akhir} + 1 × rata-rata ${TAHAP.publikasi} 1 & 2) / 8.${t.akhir_id ? ` ${TAHAP.publikasi} 2 langsung dibuat dengan jadwal & tim ${TAHAP.akhir}.` : ""}`
          : `Satu naskah publikasi; nilai akhir = (2 × ${TAHAP.proposal} + 5 × ${TAHAP.akhir} + 1 × ${TAHAP.publikasi}) / 8.${mbr ? ` ${TAHAP.publikasi} 2 yang belum dinilai akan dihapus.` : ""}`,
        ok: "Ubah" }))) return;
      try {
        if (gantiProgram) await q(SP().from("tugas_akhir").update({ program: progBaru, jumlah_naskah: nBaru }).eq("id", id));
        await q(SP().from("tugas_akhir").update({
          status: fStatus.value, judul_proposal: fJP.value.trim() || null, judul_akhir: fJA.value.trim() || null,
          link_proposal: fLP.value.trim() || null, link_naskah: fLN.value.trim() || null, catatan_admin: fCat.value.trim() || null,
          ...nilaiTanggalTA(t, fMulai, fSelesai, fStatus.value),
        }).eq("id", id));
        if (fPb.value && fPb.value !== t.pembimbing_id) {
          await q(SP().from("pembimbing").upsert({ tugas_akhir_id: id, urutan: 1, orang_id: fPb.value }, { onConflict: "tugas_akhir_id,urutan" }));
        }
        if ((fPb2.value || null) !== (t.pembimbing2_id || null)) {
          if (!fPb2.value) await q(SP().from("pembimbing").delete().eq("tugas_akhir_id", id).eq("urutan", 2));
          else await q(SP().from("pembimbing").upsert({ tugas_akhir_id: id, urutan: 2, orang_id: fPb2.value }, { onConflict: "tugas_akhir_id,urutan" }));
        }
        toast(`Data ${J.kecil} tersimpan.`, "ok");
        muatUlang();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function hapusTA() {
      const ok = await dialog({ title: `Hapus data ${J.kecil}?`, body: `Semua ujian, nilai, dan catatan ${t.nama} akan dihapus permanen (tetap tercatat di log audit).`, ok: "Hapus permanen", danger: true });
      if (!ok) return;
      try { await q(SP().from("tugas_akhir").delete().eq("id", id)); toast("Data dihapus.", "ok"); location.hash = R("/admin"); }
      catch (e) { toast(pesanError(e), "bad"); }
    }

    const kartuData = h("div", { class: "card" },
      h("div", { class: "split" }, h("h2", { text: `Data ${J.kecil}` }), h("span", { class: "muted small", text: `Sumber: ${t.sumber === "impor_sheet" ? "impor spreadsheet" : "SIPINTAS"} · diperbarui ${tgl(String(t.updated_at).slice(0, 10))}` })),
      t.catatan_admin ? h("div", { class: "notice warn", text: "Catatan: " + t.catatan_admin }) : null,
      h("div", { class: "form-grid" },
        h("div", { class: "field" }, h("label", { text: "Status" }), fStatus),
        h("div", { class: "field" }, h("label", { text: "Pembimbing utama" }), fPb,
          h("span", { class: "hint", text: `Otomatis menjadi ${J.slotNama} di setiap ujian. Mengganti pembimbing juga mengganti ${J.slotNama} pada ujian yang masih terbuka.` })),
        h("div", { class: "field" }, h("label", { text: "Pembimbing pendamping (opsional)" }), fPb2),
        fProgram ? h("div", { class: "field" }, h("label", { text: "Program" }), fProgram,
          h("span", { class: "hint", text: "Magister by Research: 1 jurnal internasional bereputasi atau 2 prosiding konferensi internasional bereputasi." })) : h("div", { class: "field" }),
        boxJalur || h("div", { class: "field" }),
        h("div", { class: "field" }, h("label", { text: "Mulai bimbingan" }), fMulai),
        h("div", { class: "field" }, h("label", { text: "Tanggal lulus / berhenti" }), fSelesai,
          h("span", { class: "hint", text: "Terisi otomatis saat status Selesai/Batal (tanggal ujian terakhir); boleh dikoreksi." })),
        h("div", { class: "field span-all" }, h("label", { text: "Judul proposal" }), fJP),
        h("div", { class: "field span-all" }, h("label", { text: J.judulAkhir }), fJA),
        h("div", { class: "field" }, h("label", { text: "Tautan proposal" }), fLP),
        h("div", { class: "field" }, h("label", { text: J.naskah }), fLN),
        h("div", { class: "field span-all" }, h("label", { text: "Catatan admin" }), fCat)),
      h("div", { class: "actions end", style: { marginTop: "16px" } },
        h("button", { class: "btn btn-danger btn-sm", type: "button", text: "Hapus data", on: { click: hapusTA } }),
        h("button", { class: "btn btn-primary", type: "button", text: `Simpan data ${J.kecil}`, on: { click: simpanTA } })));

    // --- data publikasi (tesis; MBR: naskah 1 & 2, masing-masing digabung dengan kartu ujiannya)
    const pubKe = mbr ? [1, 2] : [1];
    const pubKartu = J.tahap.includes("publikasi") ? await Promise.all(pubKe.map((ke) => kartuPublikasi(id, true, null, ke, mbr))) : [];
    const pub = !mbr ? pubKartu[0] || null : null;

    // --- ujian per tahap (MBR: naskah publikasi 1 & 2 dengan jadwal & tim yang boleh diubah terpisah)
    const blokUjian = J.tahap.flatMap((tahap) => (tahap === "publikasi" ? pubKe : [1]).map((ke) => {
      const list = ujianAll.filter((u) => u.tahap === tahap && (u.ke || 1) === ke);
      const aktif = list.filter((u) => u.status !== "dibatalkan").slice(-1)[0];
      const riwayat = list.filter((u) => u !== aktif);
      const ikut = tahap === "publikasi" && !mbr;         // Reguler: jadwal & panel mengikuti seminar akhir (hanya baca)
      const judulBlok = TAHAP[tahap] + (tahap === "publikasi" && mbr ? ` ${ke}` : "");
      const isi = [];
      if (!aktif) {
        if (tahap === "publikasi") {
          isi.push(h("div", { class: "notice info", text: `Ujian ${judulBlok.toLowerCase()} dibuat otomatis saat ${TAHAP.akhir.toLowerCase()} dijadwalkan; jadwal dan tim penguji mengikuti ${TAHAP.akhir.toLowerCase()}${mbr ? " (setelah itu boleh diubah terpisah)" : ""}.` }));
        } else {
          const fTgl = h("input", { class: "input", type: "date" });
          isi.push(!t.pembimbing_id
            ? h("div", { class: "notice warn", text: `Tetapkan pembimbing terlebih dahulu; pembimbing otomatis menjadi ${J.slotNama}.` })
            : h("div", { class: "actions" }, h("div", { class: "field" }, h("label", { text: "Tanggal" }), fTgl),
              h("button", { class: "btn btn-primary", type: "button", style: { alignSelf: "flex-end" }, text: `Jadwalkan ${TAHAP[tahap].toLowerCase()}`,
                on: { click: async () => {
                  try {
                    const next = (list.reduce((m, u) => Math.max(m, u.percobaan), 0) || 0) + 1;
                    await q(SP().from("ujian").insert({ tugas_akhir_id: id, tahap, tanggal: fTgl.value || null, percobaan: next }));
                    toast("Jadwal dibuat. Sekarang tetapkan penguji lainnya.", "ok"); muatUlang();
                  } catch (e) { toast(pesanError(e), "bad"); }
                } } })));
        }
      } else {
        if (tahap === "publikasi" && mbr) isi.push(h("div", { class: "notice info", text: `Dibuat otomatis dengan jadwal & tim ${TAHAP.akhir}. Boleh diubah terpisah di sini; selama isian belum diubah, perubahan ${TAHAP.akhir} ikut diterapkan.` }));
        isi.push(formUjian(aktif, penguji.filter((p) => p.ujian_id === aktif.id), dosen, t, muatUlang, list, ikut));
      }
      if (riwayat.length) isi.push(h("p", { class: "muted small", style: { marginTop: "10px" } },
        "Riwayat: ", riwayat.map((u) => `percobaan ${u.percobaan} (${STATUS_UJIAN[u.status]}, ${tgl(u.tanggal)})`).join("; ")));
      const kartuUjian = h("div", { class: "card" }, h("div", { class: "split" }, h("h2", { text: judulBlok }),
        aktif ? h("div", { class: "actions" }, h("span", { class: "badge " + (aktif.status === "selesai" ? "ok" : aktif.status === "dibatalkan" ? "dim" : ""), text: STATUS_UJIAN[aktif.status] }),
          aktif.dikunci ? h("span", { class: "badge dim", text: "Nilai dikunci" }) : null, aktif.percobaan > 1 ? h("span", { class: "badge warn", text: "Percobaan ke-" + aktif.percobaan }) : null) : null), isi);
      return tahap === "publikasi" && mbr ? h("div", { class: "pub-group" }, pubKartu[ke - 1].el, kartuUjian) : kartuUjian;
    }));

    tampil(
      kembali(R("/admin"), "Kembali ke daftar"),
      kepala(`Admin · ${J.nama}`, t.nama, `${t.nim}${t.email ? " · " + t.email : ""}`,
        h("div", { class: "actions" }, J.bimbinganHub ? h("a", { class: "btn btn-outline btn-sm", href: R(`/bimbingan/${t.id}`), text: "Log bimbingan" }) : null, badgeStatusTA(t.status))),
      kartuData, pub ? pub.el : null, blokUjian);
  }

  /**
   * Form satu ujian: jadwal, status, penguji, buka kunci, input atas nama.
   * Slot pembimbing (skripsi: Ketua, tesis: Penguji 2) diisi otomatis oleh database.
   * ikut = ujian naskah publikasi tesis: jadwal & panel mengikuti seminar akhir (hanya baca).
   */
  function formUjian(u, penguji, dosen, t, muatUlang, semua, ikut = false) {
    const pg = Object.fromEntries(penguji.map((p) => [p.peran, p]));
    const terbuka = u.status === "dijadwalkan" && !u.dikunci;
    const fTgl = h("input", { class: "input", type: "date", value: u.tanggal || "", readOnly: ikut });
    const fMulai = h("input", { class: "input", type: "time", value: jam(u.jam_mulai), readOnly: ikut });
    const fSelesai = h("input", { class: "input", type: "time", value: jam(u.jam_selesai), readOnly: ikut });
    const fRuang = h("input", { class: "input", list: "ruang-" + u.id, value: u.ruang || "", placeholder: "Pilih / ketik ruang", readOnly: ikut });
    const dl = h("datalist", { id: "ruang-" + u.id }, RUANG.map((r) => h("option", { value: r })));
    const fStatus = h("select", { class: "input" }, Object.entries(STATUS_UJIAN).map(([k, v]) => h("option", { value: k, text: v, selected: u.status === k })));
    const fKunci = h("input", { type: "checkbox", checked: u.dikunci });
    const slot = J.slotPb;
    const pbId = pg[slot] ? pg[slot].orang_id : t.pembimbing_id;
    const pilihan = {};
    PERAN_URUT.filter((p) => p !== slot).forEach((p) => {
      const s = pilihDosen(dosen, pg[p] ? pg[p].orang_id : null, `— pilih ${PERAN[p]} —`, [pbId]);
      if (ikut) { s.disabled = true; s.title = `Mengikuti ${TAHAP.akhir.toLowerCase()}.`; }
      else if (pg[p] && pg[p].penilaian_id) { s.disabled = true; s.title = "Penguji sudah mengisi nilai; tidak dapat diganti."; }
      pilihan[p] = s;
    });

    async function simpan() {
      const val = Object.fromEntries(Object.entries(pilihan).map(([p, s]) => [p, s.value || null]));
      const v = Object.values(val).filter(Boolean);
      if (new Set(v).size !== v.length) return toast("Dosen yang sama tidak boleh menjadi dua penguji.", "bad");
      if (v.includes(pbId)) return toast(`Pembimbing sudah menjadi ${PERAN[slot]}; pilih dosen lain.`, "bad");
      try {
        const upd = { status: fStatus.value, dikunci: fKunci.checked };
        if (!ikut) Object.assign(upd, { tanggal: fTgl.value || null, jam_mulai: fMulai.value || null, jam_selesai: fSelesai.value || null, ruang: fRuang.value.trim() || null });
        await q(SP().from("ujian").update(upd).eq("id", u.id));
        for (const [peran, sel] of Object.entries(pilihan)) {
          if (sel.disabled) continue;
          const lama = pg[peran] ? pg[peran].orang_id : null;
          if (val[peran] === lama) continue;
          if (!val[peran]) await q(SP().from("penguji").delete().eq("ujian_id", u.id).eq("peran", peran));
          else await q(SP().from("penguji").upsert({ ujian_id: u.id, peran, orang_id: val[peran] }, { onConflict: "ujian_id,peran" }));
        }
        toast("Ujian tersimpan.", "ok"); muatUlang();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function bukaKunci(p) {
      const alasan = await dialog({ title: "Buka kunci nilai?", body: `${PERAN[p.peran]} (${p.nama_gelar}) dapat mengubah dan mengirim ulang nilainya.`, ok: "Buka kunci",
        input: { label: "Alasan (wajib, tercatat di audit)", required: true, placeholder: "mis. salah ketik butir 3" } });
      if (!alasan) return;
      try { await q(SP().rpc("buka_kunci_penilaian", { p_penilaian_id: p.penilaian_id, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); muatUlang(); }
      catch (e) { toast(pesanError(e), "bad"); }
    }
    const gagal = ["ujian_ulang", "tidak_diterima", "tidak_lulus"].includes(u.hasil);
    async function ujianUlang() {
      const alasan = await dialog({
        title: gagal ? "Jadwalkan ujian ulang?" : "Sidang ulang?",
        body: `Percobaan ke-${semua.reduce((m, x) => Math.max(m, x.percobaan), 0) + 1} dibuat dengan ${PERAN[slot]} yang sama; penguji lain disalin dari ujian ini (bisa diganti). `
          + `Ujian sebelumnya tetap tersimpan sebagai riwayat, tetapi nilai akhir memakai percobaan terbaru. Status ${J.kecil} kembali ke "${TAHAP[u.tahap]}".`,
        ok: "Buat percobaan baru",
        input: { label: "Alasan (wajib, tercatat di catatan admin)", required: true,
          placeholder: gagal ? "mis. hasil sidang: ujian ulang" : "mis. revisi tidak selesai dalam batas waktu" },
      });
      if (!alasan) return;
      try {
        const next = semua.reduce((m, x) => Math.max(m, x.percobaan), 0) + 1;
        const baru = await q(SP().from("ujian").insert({ tugas_akhir_id: t.id, tahap: u.tahap, ke: u.ke || 1, percobaan: next }).select("id").single());
        const salin = penguji.filter((p) => p.peran !== slot).map((p) => ({ ujian_id: baru.id, peran: p.peran, orang_id: p.orang_id }));
        if (salin.length) await q(SP().from("penguji").upsert(salin, { onConflict: "ujian_id,peran" }));
        const statusBaru = u.tahap === "proposal" ? "seminar_proposal" : u.tahap === "akhir" ? "seminar_akhir" : null;
        const catatan = [t.catatan_admin, `${tgl(tglLokal())}: ${TAHAP[u.tahap]} ulang (percobaan ke-${next}) — ${alasan}`].filter(Boolean).join("\n");
        await q(SP().from("tugas_akhir").update({ ...(statusBaru && STATUS_TA[statusBaru] ? { status: statusBaru } : {}), catatan_admin: catatan }).eq("id", t.id));
        toast(`Percobaan ke-${next} dibuat. Atur tanggal & penguji, lalu simpan.`, "ok"); muatUlang();
      } catch (e) { toast(pesanError(e), "bad"); }
    }

    const baris = PERAN_URUT.map((peran) => {
      const p = pg[peran];
      const sk = statusNilai(p);
      return h("tr", null,
        h("td", { text: PERAN[peran] }),
        h("td", null, peran === slot ? (p ? p.nama_gelar : "— (otomatis dari pembimbing)") : pilihan[peran]),
        h("td", null, h("span", { class: "badge " + sk[1], text: sk[0] }), p && p.sumber === "admin" ? h("span", { class: "badge gold", text: "diinput admin" }) : null,
          p && p.sumber === "impor_sheet" ? h("span", { class: "badge dim", text: "impor sheet" }) : null),
        h("td", { class: "num", text: p && p.penilaian_id ? f2(p.nilai) : "—" }),
        h("td", { class: "nowrap" }, p && terbuka ? h("div", { class: "actions" },
          p.dikunci ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Buka kunci", on: { click: () => bukaKunci(p) } })
            : h("a", { class: "btn btn-ghost btn-sm", href: R(`/nilai/${u.id}?peran=${peran}`), text: p.penilaian_id ? "Lanjutkan input" : "Input atas nama" })) : null));
    });

    const it = infoTutup.by.get(u.id);
    const wajibBA = !!(infoTutup.aturan && infoTutup.aturan.wajib_ba);
    const noteTutup = u.ditutup_otomatis_at
      ? h("div", { class: "notice ok", text: `Ujian ditutup & dikunci otomatis oleh sistem pada ${tglJam(u.ditutup_otomatis_at)} (semua nilai sudah masuk, admin belum menutup dalam ${jedaTeks()}).` })
      : it ? (wajibBA && !it.ba_terisi
          ? h("div", { class: "notice warn", text: `Semua nilai sudah masuk (${tglJam(it.final_at)}), tetapi hasil Berita Acara belum diisi. Ujian baru otomatis Selesai & dikunci setelah hasil BA diisi${it.tertahan ? "" : " dan lewat " + tglJam(it.tutup_at)}.` })
          : h("div", { class: "notice info", text: `Semua nilai sudah masuk (${tglJam(it.final_at)}). Bila tidak ditutup manual, ujian otomatis Selesai & dikunci pada ${tglJam(it.tutup_at)}.` }))
      : null;
    return h("div", null,
      noteTutup,
      ikut ? h("div", { class: "notice info", text: `Jadwal dan tim penguji mengikuti ${TAHAP.akhir.toLowerCase()}. Ubah di kartu ${TAHAP.akhir} di atas.` }) : null,
      h("div", { class: "form-grid" },
        h("div", { class: "field" }, h("label", { text: "Tanggal" }), fTgl),
        h("div", { class: "field" }, h("label", { text: "Jam mulai" }), fMulai),
        h("div", { class: "field" }, h("label", { text: "Jam selesai" }), fSelesai),
        h("div", { class: "field" }, h("label", { text: "Ruang" }), fRuang, dl),
        h("div", { class: "field" }, h("label", { text: "Status ujian" }), fStatus),
        h("div", { class: "field" }, h("span", { class: "label", text: "Kunci nilai" }),
          h("label", { class: "actions", style: { height: "42px" } }, fKunci, h("span", { class: "small", text: "Kunci semua nilai (ujian final)" })))),
      h("div", { class: "table-wrap", style: { marginTop: "14px" } }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Peran", "Dosen", "Status nilai", "Nilai", ""].map((x, i) => h("th", { class: i === 3 ? "num" : "", text: x })))),
        h("tbody", null, baris))),
      h("div", { class: "actions end", style: { marginTop: "14px" } },
        !ikut && u.status === "selesai" && (gagal || t.status === "revisi_" + u.tahap)   // tidak lulus, atau masih tertahan di revisi tahap ini
          ? h("button", { class: "btn btn-outline btn-sm", type: "button", title: gagal ? "" : "Mis. mahasiswa tidak menyelesaikan revisi dalam batas waktu",
              text: gagal ? "Jadwalkan ujian ulang" : "Sidang ulang (revisi tidak selesai)", on: { click: ujianUlang } }) : null,
        h("a", { class: "btn btn-outline", href: R(`/ba/${u.id}`), text: "Berita acara" }),
        h("button", { class: "btn btn-primary", type: "button", text: ikut ? "Simpan status" : "Simpan ujian & penguji", on: { click: simpan } })));
  }

  /* ================================================================ ADMIN — DETAIL DISERTASI */
  async function viewAdminTADisertasi(id) {
    memuat();
    const [t, dosen, tamu, ujianAll, pubRows] = await Promise.all([
      q(SP().from("v_ta").select("*").eq("id", id).maybeSingle()),
      dosenList(), tamuList(),
      q(SP().from("ujian").select("*").eq("tugas_akhir_id", id).order("percobaan")),
      q(SP().from("publikasi").select("ke").eq("tugas_akhir_id", id)),
    ]);
    if (!t || t.jenis !== JENIS) return halamanError("Data tidak ditemukan", "Data disertasi ini tidak ada atau di luar cakupan admin Anda.", h("a", { class: "btn btn-primary", href: R("/admin"), text: "Kembali" }));
    const penguji = ujianAll.length ? await q(SP().from("v_penguji").select("*").in("ujian_id", ujianAll.map((u) => u.id))) : [];
    const muatUlang = () => viewAdminTADisertasi(id);
    const pbIds = [t.pembimbing_id, t.pembimbing2_id, t.pembimbing3_id];

    // --- data disertasi + tim promotor
    const fStatus = h("select", { class: "input" }, Object.entries(STATUS_TA).map(([k, v]) => h("option", { value: k, text: v, selected: t.status === k })));
    const kosongPb = (i) => i === 0 ? "— pilih promotor —" : "— tidak ada —";
    const fPb = pbIds.map((v, i) => pilihDosen(dosen, v || null, kosongPb(i), [], tamu));
    fPb.forEach((x, i) => x.setAttribute("aria-label", J.labelPb[i]));
    const fJP = h("textarea", { class: "input", rows: 2, value: t.judul_proposal || "", placeholder: "Judul usulan penelitian (Ujian Komprehensif)" });
    const fJA = h("textarea", { class: "input", rows: 2, value: t.judul_akhir || "", placeholder: "Judul disertasi" });
    const fLP = h("input", { class: "input", type: "url", value: t.link_proposal || "", placeholder: "https://…" });
    const fLN = h("input", { class: "input", type: "url", value: t.link_naskah || "", placeholder: "https://…" });
    const fCat = h("textarea", { class: "input", rows: 2, value: t.catatan_admin || "", placeholder: "Catatan internal admin (kosongkan bila sudah beres)" });
    const [fMulai, fSelesai] = fieldTanggalTA(t);

    async function simpanTA() {
      for (const [f, n] of [[fLP, "proposal"], [fLN, "naskah"]]) if (f.value.trim() && !/^https:\/\//.test(f.value.trim())) return toast(`Tautan ${n} harus diawali https://`, "bad");
      const baru = fPb.map((s) => s.value || null);
      if (!baru[0]) return toast("Promotor wajib diisi.", "bad");
      const isi = baru.filter(Boolean);
      if (new Set(isi).size !== isi.length) return toast("Promotor dan ko-promotor tidak boleh orang yang sama.", "bad");
      try {
        await q(SP().from("tugas_akhir").update({
          status: fStatus.value, judul_proposal: fJP.value.trim() || null, judul_akhir: fJA.value.trim() || null,
          link_proposal: fLP.value.trim() || null, link_naskah: fLN.value.trim() || null, catatan_admin: fCat.value.trim() || null,
          ...nilaiTanggalTA(t, fMulai, fSelesai, fStatus.value),
        }).eq("id", id));
        const berubah = [0, 1, 2].filter((i) => (baru[i] || null) !== (pbIds[i] || null));
        // hapus dulu yang berubah (mencegah bentrok saat menukar urutan), lalu tambahkan yang baru
        for (const i of berubah) if (pbIds[i]) await q(SP().from("pembimbing").delete().eq("tugas_akhir_id", id).eq("urutan", i + 1));
        for (const i of berubah) if (baru[i]) await q(SP().from("pembimbing").insert({ tugas_akhir_id: id, urutan: i + 1, orang_id: baru[i] }));
        toast("Data disertasi tersimpan.", "ok");
        muatUlang();
      } catch (e) { toast(pesanError(e), "bad"); muatUlang(); }
    }
    async function hapusTA() {
      const ok = await dialog({ title: "Hapus data disertasi?", body: `Semua ujian, nilai, dan berita acara ${t.nama} akan dihapus permanen (tetap tercatat di log audit).`, ok: "Hapus permanen", danger: true });
      if (!ok) return;
      try { await q(SP().from("tugas_akhir").delete().eq("id", id)); toast("Data dihapus.", "ok"); location.hash = R("/admin"); }
      catch (e) { toast(pesanError(e), "bad"); }
    }
    const kartuData = h("div", { class: "card" },
      h("div", { class: "split" }, h("h2", { text: "Data disertasi & tim promotor" }), h("span", { class: "muted small", text: `Sumber: ${t.sumber === "impor_sheet" ? "impor spreadsheet" : "SIPINTAS"} · diperbarui ${tgl(String(t.updated_at).slice(0, 10))}` })),
      t.catatan_admin ? h("div", { class: "notice warn", text: "Catatan: " + t.catatan_admin }) : null,
      h("div", { class: "form-grid" },
        h("div", { class: "field" }, h("label", { text: "Status (tahap berjalan)" }), fStatus),
        h("div", { class: "field" }, h("label", { text: "Mulai bimbingan (promotor)" }), fMulai),
        h("div", { class: "field" }, h("label", { text: "Tanggal lulus / berhenti" }), fSelesai),
        fPb.map((s, i) => h("div", { class: "field" }, h("label", { text: J.labelPb[i] + (i === 0 ? " *" : "") }), s)),
        h("div", { class: "field span-all" },
          h("span", { class: "hint", text: "Promotor/Ko-Promotor otomatis menjadi penilai di Ujian Komprehensif, Seminar 1–2, Ujian Tertutup, Naskah Akhir, dan Kinerja; perubahan ikut ke ujian yang masih terbuka. Promotor dari luar departemen: tambahkan sebagai penguji eksternal." }),
          h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "+ Penguji/promotor eksternal", on: { click: async () => { if (await dialogTamu()) muatUlang(); } } })),
        h("div", { class: "field span-all" }, h("label", { text: "Judul usulan penelitian" }), fJP),
        h("div", { class: "field span-all" }, h("label", { text: "Judul disertasi" }), fJA),
        h("div", { class: "field" }, h("label", { text: "Tautan usulan/proposal" }), fLP),
        h("div", { class: "field" }, h("label", { text: "Tautan naskah disertasi" }), fLN),
        h("div", { class: "field span-all" }, h("label", { text: "Catatan admin" }), fCat)),
      h("div", { class: "actions end", style: { marginTop: "16px" } },
        h("button", { class: "btn btn-danger btn-sm", type: "button", text: "Hapus data", on: { click: hapusTA } }),
        h("button", { class: "btn btn-primary", type: "button", text: "Simpan data disertasi", on: { click: simpanTA } })));

    // --- satu kartu per tahap (publikasi: per naskah)
    function blokTahap(tahap, ke = 1, judulKartu = TAHAP[tahap]) {
      const list = ujianAll.filter((u) => u.tahap === tahap && (u.ke || 1) === ke);
      const aktif = list.filter((u) => u.status !== "dibatalkan").slice(-1)[0];
      const riwayat = list.filter((u) => u !== aktif);
      const isi = [];
      if (!aktif) {
        const fTgl = h("input", { class: "input", type: "date" });
        const butuhPb = peranTahap(tahap).some((x) => x.dari_pembimbing);
        isi.push(butuhPb && !t.pembimbing_id
          ? h("div", { class: "notice warn", text: "Tetapkan Promotor terlebih dahulu; tim promotor otomatis menjadi penilai." })
          : h("div", { class: "actions" }, h("div", { class: "field" }, h("label", { text: "Tanggal" }), fTgl),
            h("button", { class: "btn btn-primary", type: "button", style: { alignSelf: "flex-end" }, text: `Jadwalkan ${judulKartu.toLowerCase()}`,
              on: { click: async () => {
                try {
                  const next = list.reduce((m, u) => Math.max(m, u.percobaan), 0) + 1;
                  await q(SP().from("ujian").insert({ tugas_akhir_id: id, tahap, ke, tanggal: fTgl.value || null, percobaan: next }));
                  toast("Jadwal dibuat. Sekarang tetapkan penilai lainnya.", "ok"); muatUlang();
                } catch (e) { toast(pesanError(e), "bad"); }
              } } })));
      } else {
        isi.push(formUjianDisertasi(aktif, penguji.filter((p) => p.ujian_id === aktif.id), dosen, tamu, t, muatUlang, list));
      }
      if (riwayat.length) isi.push(h("p", { class: "muted small", style: { marginTop: "10px" } },
        "Riwayat: ", riwayat.map((u) => `percobaan ${u.percobaan} (${STATUS_UJIAN[u.status]}, ${tgl(u.tanggal)})`).join("; ")));
      return h("div", { class: "card", id: `tahap-${tahap}-${ke}` }, h("div", { class: "split" }, h("h2", { text: judulKartu }),
        aktif ? h("div", { class: "actions" }, h("span", { class: "badge " + (aktif.status === "selesai" ? "ok" : aktif.status === "dibatalkan" ? "dim" : ""), text: STATUS_UJIAN[aktif.status] }),
          aktif.dikunci ? h("span", { class: "badge dim", text: "Nilai dikunci" }) : null, aktif.percobaan > 1 ? h("span", { class: "badge warn", text: "Percobaan ke-" + aktif.percobaan }) : null) : null), isi);
    }

    // publikasi ke-1..3
    const sp = st("pub:" + id, { n: 1 });
    const nAda = Math.max(1, ...pubRows.map((r) => r.ke), ...ujianAll.filter((u) => u.tahap === "publikasi").map((u) => u.ke || 1));
    sp.n = Math.min(3, Math.max(sp.n, nAda));
    const blokPub = [];
    for (let ke = 1; ke <= sp.n; ke++) {
      const kp = await kartuPublikasi(id, true, null, ke);
      blokPub.push(h("div", { class: "pub-group" }, kp.el, blokTahap("publikasi", ke, `Penilaian publikasi ke-${ke}`)));
    }
    const tombolPub = sp.n < 3 ? h("button", { class: "btn btn-outline", type: "button", text: `+ Tambah publikasi ke-${sp.n + 1}`, on: { click: () => { sp.n += 1; muatUlang(); } } }) : null;

    const navTahap = h("div", { class: "toolbar" }, J.tahap.map((tp) => h("a", { class: "btn btn-ghost btn-sm", href: "#",
      on: { click: (e) => { e.preventDefault(); const el = document.getElementById(`tahap-${tp}-1`); if (el) el.scrollIntoView({ behavior: "smooth" }); } }, text: TAHAP[tp] })));

    tampil(
      kembali(R("/admin"), "Kembali ke daftar"),
      kepala("Admin · Disertasi", t.nama, `${t.nim}${t.email ? " · " + t.email : ""}`, badgeStatusTA(t.status)),
      kartuData, navTahap,
      J.tahap.filter((tp) => tp !== "publikasi" && J.tahap.indexOf(tp) < J.tahap.indexOf("publikasi")).map((tp) => blokTahap(tp)),
      h("h2", { class: "section-title", text: "Publikasi" }),
      h("p", { class: "muted small", text: "Tim penilai tiap naskah boleh berbeda dari Tim Penilai Kelayakan Naskah. Nilai Publikasi = rata-rata nilai semua naskah." }),
      blokPub, tombolPub ? h("div", { class: "actions", style: { margin: "0 0 18px" } }, tombolPub) : null,
      J.tahap.filter((tp) => J.tahap.indexOf(tp) > J.tahap.indexOf("publikasi")).map((tp) => blokTahap(tp)));
  }

  /** Form satu ujian disertasi: jadwal, status, penilai sesuai peran_tahap (slot tim promotor otomatis), buka kunci, input atas nama. */
  function formUjianDisertasi(u, penguji, dosen, tamu, t, muatUlang, semua) {
    const pg = Object.fromEntries(penguji.map((p) => [p.peran, p]));
    const terbuka = u.status === "dijadwalkan" && !u.dikunci;
    const peranList = peranTahap(u.tahap);
    const slotIds = peranList.filter((x) => x.dari_pembimbing && pg[x.peran]).map((x) => pg[x.peran].orang_id);
    const fTgl = h("input", { class: "input", type: "date", value: u.tanggal || "" });
    const fMulai = h("input", { class: "input", type: "time", value: jam(u.jam_mulai) });
    const fSelesai = h("input", { class: "input", type: "time", value: jam(u.jam_selesai) });
    const fRuang = h("input", { class: "input", list: "ruang-" + u.id, value: u.ruang || "", placeholder: "Pilih / ketik ruang" });
    const dl = h("datalist", { id: "ruang-" + u.id }, RUANG.map((r) => h("option", { value: r })));
    const fStatus = h("select", { class: "input" }, Object.entries(STATUS_UJIAN).map(([k, v]) => h("option", { value: k, text: v, selected: u.status === k })));
    const fKunci = h("input", { type: "checkbox", checked: u.dikunci });
    const pilihan = {};
    peranList.filter((x) => !x.dari_pembimbing).forEach((x) => {
      const sel = pilihDosen(dosen, pg[x.peran] ? pg[x.peran].orang_id : null, `— pilih ${x.label} —`, slotIds, tamu);
      sel.setAttribute("aria-label", x.label);
      if (pg[x.peran] && pg[x.peran].penilaian_id) { sel.disabled = true; sel.title = "Penilai sudah mengisi nilai; tidak dapat diganti."; }
      pilihan[x.peran] = sel;
    });

    async function simpan() {
      const val = Object.fromEntries(Object.entries(pilihan).map(([p, s]) => [p, s.value || null]));
      const v = [...Object.values(val).filter(Boolean), ...slotIds];
      if (new Set(v).size !== v.length) return toast("Satu orang hanya boleh memegang satu peran dalam satu ujian.", "bad");
      try {
        await q(SP().from("ujian").update({ status: fStatus.value, dikunci: fKunci.checked, tanggal: fTgl.value || null,
          jam_mulai: fMulai.value || null, jam_selesai: fSelesai.value || null, ruang: fRuang.value.trim() || null }).eq("id", u.id));
        // hapus dulu yang dikosongkan/diganti, lalu isi yang baru (mencegah bentrok satu orang dua peran saat menukar)
        for (const [peran, sel] of Object.entries(pilihan)) {
          if (sel.disabled) continue;
          const lama = pg[peran] ? pg[peran].orang_id : null;
          if (lama && val[peran] !== lama) await q(SP().from("penguji").delete().eq("ujian_id", u.id).eq("peran", peran));
        }
        for (const [peran, sel] of Object.entries(pilihan)) {
          if (sel.disabled) continue;
          const lama = pg[peran] ? pg[peran].orang_id : null;
          if (val[peran] && val[peran] !== lama) await q(SP().from("penguji").insert({ ujian_id: u.id, peran, orang_id: val[peran] }));
        }
        const kurang = peranList.filter((x) => x.wajib && !x.dari_pembimbing && !val[x.peran]).map((x) => x.label);
        toast(kurang.length ? `Ujian tersimpan. Belum ditetapkan: ${kurang.join(", ")}.` : "Ujian tersimpan.", kurang.length ? "" : "ok");
        muatUlang();
      } catch (e) { toast(pesanError(e), "bad"); muatUlang(); }
    }
    async function bukaKunci(p) {
      const alasan = await dialog({ title: "Buka kunci nilai?", body: `${p.label_peran || PERAN[p.peran]} (${p.nama_gelar}) dapat mengubah dan mengirim ulang nilainya.`, ok: "Buka kunci",
        input: { label: "Alasan (wajib, tercatat di audit)", required: true, placeholder: "mis. salah ketik butir 2" } });
      if (!alasan) return;
      try { await q(SP().rpc("buka_kunci_penilaian", { p_penilaian_id: p.penilaian_id, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); muatUlang(); }
      catch (e) { toast(pesanError(e), "bad"); }
    }
    async function ujianUlang() {
      const ok = await dialog({ title: "Jadwalkan ujian ulang?", body: "Percobaan baru dibuat; tim promotor terisi otomatis, penilai lain diatur ulang. Ujian sebelumnya tetap tersimpan sebagai riwayat.", ok: "Buat percobaan baru" });
      if (!ok) return;
      try {
        const next = semua.reduce((m, x) => Math.max(m, x.percobaan), 0) + 1;
        await q(SP().from("ujian").insert({ tugas_akhir_id: t.id, tahap: u.tahap, ke: u.ke || 1, percobaan: next }));
        toast("Percobaan baru dibuat.", "ok"); muatUlang();
      } catch (e) { toast(pesanError(e), "bad"); }
    }

    const baris = peranList.filter((x) => !x.dari_pembimbing || pg[x.peran] || x.wajib).map((x) => {
      const p = pg[x.peran];
      const sk = statusNilai(p);
      return h("tr", null,
        h("td", null, x.label, x.wajib ? null : h("span", { class: "muted small", text: " (opsional)" })),
        h("td", null, x.dari_pembimbing ? (p ? [p.nama_gelar, p.tamu ? h("span", { class: "badge dim", text: "eksternal" }) : null] : h("span", { class: "muted", text: `— otomatis dari ${J.labelPb[x.dari_pembimbing - 1]}` }))
          : pilihan[x.peran]),
        h("td", null, h("span", { class: "badge " + sk[1], text: sk[0] }), p && p.sumber === "admin" ? h("span", { class: "badge gold", text: "diinput admin" }) : null,
          p && p.sumber === "impor_sheet" ? h("span", { class: "badge dim", text: "impor sheet" }) : null),
        h("td", { class: "num", text: p && p.penilaian_id ? f2(p.nilai) : "—" }),
        h("td", { class: "nowrap" }, p && terbuka ? h("div", { class: "actions" },
          p.dikunci ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Buka kunci", on: { click: () => bukaKunci(p) } })
            : h("a", { class: "btn btn-ghost btn-sm", href: R(`/nilai/${u.id}?peran=${x.peran}`), text: p.penilaian_id ? "Lanjutkan input" : "Input atas nama" })) : null));
    });

    return h("div", null,
      h("div", { class: "form-grid" },
        h("div", { class: "field" }, h("label", { text: "Tanggal" }), fTgl),
        h("div", { class: "field" }, h("label", { text: "Jam mulai" }), fMulai),
        h("div", { class: "field" }, h("label", { text: "Jam selesai" }), fSelesai),
        h("div", { class: "field" }, h("label", { text: "Ruang" }), fRuang, dl),
        h("div", { class: "field" }, h("label", { text: "Status ujian" }), fStatus),
        h("div", { class: "field" }, h("span", { class: "label", text: "Kunci nilai" }),
          h("label", { class: "actions", style: { height: "42px" } }, fKunci, h("span", { class: "small", text: "Kunci semua nilai (ujian final)" })))),
      h("div", { class: "table-wrap", style: { marginTop: "14px" } }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["Peran", "Penilai", "Status nilai", "Nilai", ""].map((x, i) => h("th", { class: i === 3 ? "num" : "", text: x })))),
        h("tbody", null, baris))),
      h("div", { class: "actions end", style: { marginTop: "14px" } },
        ["tidak_lulus", "lulus_perbaikan_sidang"].includes(u.hasil) && u.status === "selesai"
          ? h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Jadwalkan ujian ulang", on: { click: ujianUlang } }) : null,
        adaBA(u.tahap) ? h("a", { class: "btn btn-outline", href: R(`/ba/${u.id}`), text: u.tahap === "kelayakan" ? "BA rapat" : "Berita acara" }) : null,
        h("button", { class: "btn btn-primary", type: "button", text: "Simpan ujian & penilai", on: { click: simpan } })));
  }

  /* ================================================================ MUSYAWARAH NILAI (skripsi · seminar akhir)
   * Penguji mengirim nilai tanpa dikunci; setelah ketiga nilai masuk, Ketua Tim Penguji membacakan PERNYATAAN
   * (nilai proposal & seminar akhir per penguji, rata-rata, nilai akhir, huruf) lalu menekan "Semua setuju — kunci
   * nilai". Isi pernyataan & peringatan selisih dihitung server (sipintas.musyawarah_ringkasan); kunci lewat
   * sipintas.musyawarah_sepakati dengan sidik 'versi' agar ditolak bila ada nilai yang berubah setelah dibacakan. */
  const aturanMus = {};
  async function musyawarahAktif(tahap) {
    const k = JENIS + "/" + tahap;
    if (!(k in aturanMus)) {
      try {
        const r = await q(SP().from("aturan_musyawarah").select("aktif").eq("jenis", JENIS).eq("tahap", tahap));
        aturanMus[k] = !!(r[0] && r[0].aktif);
      } catch (e) { console.warn("[SIPINTAS] aturan musyawarah:", pesanError(e)); aturanMus[k] = false; }
    }
    return aturanMus[k];
  }
  const angkaBaca = (v) => v === null || v === undefined || v === "" ? "—" : bulat2(v).toLocaleString("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  const statusNilai = (p) => !p ? ["Belum ditetapkan", "dim"] : p.dikunci ? ["Final", "ok"] : p.terkirim ? ["Terkirim", "info"]
    : p.penilaian_id ? ["Draf", "warn"] : ["Belum dinilai", "bad"];

  /**
   * Dialog pernyataan Ketua Tim Penguji.
   * opsi.sebelum: async () => void — dijalankan sebelum memuat (mis. mengirim nilai Ketua yang belum terkirim)
   * opsi.setelah: () => void — dipanggil setelah nilai disepakati & dikunci
   * opsi.baKe: href halaman Berita Acara (tombol setelah sepakat)
   */
  async function bukaPernyataan(ujianId, opsi = {}) {
    const dlg = $("#dialog");
    if (dlg.open) dlg.close();
    dlg.className = "dialog dlg-lebar dlg-pernyataan";
    const tutup = () => { dlg.close(); dlg.className = "dialog"; };
    dlg.oncancel = (e) => { e.preventDefault(); tutup(); };
    dlg.replaceChildren(h("div", { class: "dlg-body" }, h("div", { class: "loading-screen" }, h("span", { class: "spinner", "aria-hidden": "true" }), h("p", { text: "Menyiapkan pernyataan…" }))));
    dlg.showModal();
    let data;
    async function muat() {
      try {
        if (opsi.sebelum) await opsi.sebelum();
        data = await q(SP().rpc("musyawarah_ringkasan", { p_ujian_id: ujianId }));
        gambar();
      } catch (e) { tutup(); toast(pesanError(e), "bad"); }
    }
    const tahapNama = (t) => (/skripsi|tesis|disertasi/i.test(t.label) ? t.label : `${t.label} ${J.nama}`);
    function kalimatTahap(t, akhirKalimat) {
      const n = t.nilai || [];
      const bagian = [];
      n.forEach((x, i) => {
        const sambung = i === 0 ? "" : i === n.length - 1 ? ", dan " : ", ";
        bagian.push(sambung, h("b", { text: angkaBaca(x.nilai) }), ` dari ${x.label}`, x.nilai === null ? h("span", { class: "belum", text: " (belum dikirim)" }) : null);
      });
      return h("p", null, `pada ${tahapNama(t)}${t.tanggal ? " tanggal " : ""}`, t.tanggal ? h("b", { text: tgl(t.tanggal) }) : null,
        t.percobaan > 1 ? ` (percobaan ke-${t.percobaan})` : "", " memperoleh nilai ", bagian,
        ", dengan nilai rata-rata ", h("b", { text: angkaBaca(t.na) }), akhirKalimat);
    }
    function gambar() {
      const d = data, tahapan = d.tahapan || [];
      const selesai = !!d.musyawarah;
      const bolehKunci = d.boleh_sepakati && d.perlu_musyawarah && d.ujian_terbuka && !selesai;
      const per = d.peringatan || [];
      const kurang = [];
      tahapan.filter((t) => t.ini).forEach((t) => (t.nilai || []).forEach((x) => { if (x.nilai === null) kurang.push(x.label); }));
      const cekBahas = per.length ? h("input", { type: "checkbox", id: "cekBahas" }) : null;
      const fCatatan = h("textarea", { class: "input", rows: 2, maxlength: 2000, placeholder: "Opsional — mis. hasil pembahasan selisih nilai" });
      const btnKunci = h("button", { class: "btn btn-primary", type: "button", text: "Semua setuju — kunci nilai", disabled: !d.lengkap,
        on: { click: sepakati } });
      const btnMuat = h("button", { class: "btn btn-outline", type: "button", text: "↻ Muat ulang", on: { click: () => { btnMuat.disabled = true; muat(); } } });
      const huruf = d.huruf ? h("span", { class: "huruf-besar", text: d.huruf }) : h("b", { text: "—" });
      const tahapSebelum = tahapan.filter((t) => !t.ini), tahapIni = tahapan.filter((t) => t.ini);
      const bobot = tahapan.map((t) => `${t.label} ×${Number(t.bobot)}`).join(", ");
      const teks = h("div", { class: "pernyataan" },
        h("p", null, "Berdasarkan hasil penilaian tim penguji, mahasiswa atas nama ", h("b", { text: d.nama }), ", NIM ", h("b", { text: d.nim || "—" }),
          `, dengan judul ${J.kecil} “`, h("b", { text: d.judul || "—" }), "”:"),
        tahapSebelum.map((t) => kalimatTahap(t, ";")),
        tahapIni.map((t) => kalimatTahap(t, ".")),
        h("p", null, `Dengan demikian, nilai akhir ${J.kecil} adalah `, h("b", { text: angkaBaca(d.nilai_akhir) }), ` (${bobot}), dan mahasiswa yang bersangkutan memperoleh nilai `,
          huruf, "."),
        h("p", { class: "tanya", text: "Apakah Bapak/Ibu tim penguji setuju?" }));
      const tabel = h("div", { class: "table-wrap" }, h("table", { class: "data ringkas-musy" },
        h("thead", null, h("tr", null, h("th", { text: "Tahap" }), (tahapan[0] ? tahapan[0].nilai : []).map((x) => h("th", { class: "num", text: x.label })),
          h("th", { class: "num", text: "Rata-rata" }))),
        h("tbody", null, tahapan.map((t) => h("tr", { class: t.ini ? "ini" : "" }, h("td", null, h("b", { text: t.label }), h("div", { class: "muted small", text: tgl(t.tanggal) })),
          (t.nilai || []).map((x) => h("td", { class: "num" + (per.some((p) => p.tahap === t.tahap && p.tingkat === "tinggi") ? " tandai" : "") },
            h("div", { text: f2(x.nilai) }), h("div", { class: "muted small", text: x.dikunci ? "terkunci" : x.terkirim ? "terkirim" : x.ada ? "belum dikirim ulang" : "belum" }))),
          h("td", { class: "num", style: { fontWeight: 700 }, text: f2(t.na) })))),
        h("tfoot", null, h("tr", null, h("td", { colspan: (tahapan[0] ? tahapan[0].nilai.length : 3) + 1, style: { fontWeight: 700 }, text: `Nilai akhir ${J.kecil} (${bobot})` }),
          h("td", { class: "num", style: { fontWeight: 800 } }, f2(d.nilai_akhir), d.huruf ? h("span", { class: "badge ok", style: { marginLeft: "6px" }, text: d.huruf }) : null)))));
      const kotakPer = per.length ? h("div", { class: "notice " + (per.some((p) => p.tingkat === "tinggi") ? "bad" : "warn") + " per-musy" },
        h("b", { text: "Perhatian — selisih nilai antarpenguji" }),
        h("ul", null, per.map((p) => h("li", null, h("span", { class: "badge " + (p.tingkat === "tinggi" ? "bad" : "warn"), text: p.tingkat === "tinggi" ? "tinggi" : "perhatian" }), " ", p.teks))),
        h("p", { class: "small", style: { margin: "6px 0 0" }, text: `Ditandai bila selisih ≥ ${Number(d.ambang.perhatian).toLocaleString("id-ID")} poin (perhatian) atau ≥ ${Number(d.ambang.tinggi).toLocaleString("id-ID")} poin (tinggi), termasuk nilai Ketua Sidang/pembimbing yang jauh di atas rata-rata penguji. Bahas dulu sebelum mengunci.` }))
        : h("div", { class: "notice ok per-musy", text: "Tidak ada selisih nilai antarpenguji yang perlu diperhatikan." });
      const status = selesai
        ? h("div", { class: "notice ok" }, h("b", { text: "Sudah disepakati. " }),
          `Nilai dikunci pada ${tglJam(d.musyawarah.disepakati_at)}${d.musyawarah.oleh ? " oleh " + d.musyawarah.oleh : ""}`,
          d.musyawarah.cara === "otomatis" ? " (otomatis saat ujian ditutup)" : d.musyawarah.cara === "admin" ? " (admin)" : "", ".",
          d.musyawarah.catatan ? h("div", { class: "small", style: { marginTop: "4px" }, text: "Catatan: " + d.musyawarah.catatan }) : null)
        : !d.lengkap ? h("div", { class: "notice info" }, h("b", { text: "Menunggu nilai. " }),
          `Belum terkirim: ${kurang.join(", ") || "—"}. Penguji mengirim (atau mengirim ulang) nilai dari halaman penilaiannya, lalu klik “Muat ulang”.`)
        : !d.perlu_musyawarah ? h("div", { class: "notice info", text: "Tahap ini tidak memakai penguncian lewat musyawarah." }) : null;
      dlg.replaceChildren(
        h("div", { class: "dlg-body" },
          h("div", { class: "musy-kepala" }, h("div", { class: "dlg-ikon info", "aria-hidden": "true" }, h("span", { text: "§" })),
            h("div", null, h("p", { class: "eyebrow", text: `${J.nama} · ${tahapIni[0] ? tahapNama(tahapIni[0]) : ""}` }),
              h("h2", { text: "Pernyataan Ketua Tim Penguji" }),
              h("p", { class: "muted small", text: bolehKunci ? "Bacakan pernyataan ini di hadapan tim penguji. Bila semua setuju, kunci nilai." : "Pernyataan yang dibacakan Ketua Tim Penguji sebelum nilai dikunci." }))),
          status, teks, kotakPer, tabel,
          bolehKunci && d.lengkap ? h("div", { class: "musy-kunci" },
            cekBahas ? h("label", { class: "cek" }, cekBahas, h("span", { text: "Selisih nilai di atas sudah dibahas dan disepakati tim penguji." })) : null,
            h("label", { class: "label", text: "Catatan musyawarah" }), fCatatan) : null),
        h("div", { class: "dlg-foot" },
          selesai && opsi.baKe ? h("a", { class: "btn btn-outline", href: opsi.baKe, on: { click: tutup }, text: "Ke Berita Acara" }) : null,
          btnMuat,
          h("button", { class: "btn btn-outline", type: "button", text: bolehKunci ? "Belum sepakat" : "Tutup", title: bolehKunci ? "Tutup; penguji mengubah nilai lalu mengirim ulang" : null, on: { click: tutup } }),
          bolehKunci ? btnKunci : null));
      async function sepakati() {
        if (cekBahas && !cekBahas.checked) { toast("Centang bahwa selisih nilai sudah dibahas.", "bad"); cekBahas.focus(); return; }
        btnKunci.disabled = true;
        try {
          const r = await q(SP().rpc("musyawarah_sepakati", { p_ujian_id: ujianId, p_versi: d.versi, p_selisih_dibahas: !!(cekBahas && cekBahas.checked),
            p_catatan: fCatatan.value.trim() || null }));
          toast(`Nilai disepakati dan dikunci${r.huruf ? " — huruf " + r.huruf : ""}.`, "ok");
          if (opsi.setelah) opsi.setelah();
          await muat();
        } catch (e) {
          toast(pesanError(e), "bad"); btnKunci.disabled = false;
          if (/berubah/i.test(pesanError(e))) muat();
        }
      }
    }
    await muat();
  }

  /* ================================================================ BIMBINGAN SKRIPSI (log dari Hub Mahasiswa)
   * Mahasiswa mencatat di Hub Mahasiswa (tab Skripsi); dosen pembimbing menanggapi, mengubah, dan menghapus di sini;
   * admin/pemantau/pejabat memantau (baca saja). Data lewat RPC sipintas.bimbingan_* (tabel tidak dibuka langsung). */
  const bolehPantauBimbingan = () => !modeDosen && (pantauOf(JENIS) || !!(me && (me.superadmin || me.eksekutif)));
  function barProgres(v) {
    if (v === null || v === undefined) return h("span", { class: "muted", text: "—" });
    return h("span", { class: "bar-progres", title: `Progres ${v}%` }, h("i", null, h("span", { style: { width: Math.max(0, Math.min(100, v)) + "%" } })), h("b", { text: v + "%" }));
  }
  async function viewBimbingan(params) {
    memuat();
    const s = st("bimbingan", () => ({ cakupan: isDosen || !bolehPantauBimbingan() ? "saya" : "semua", selesai: false, cari: "", page: 1, size: 25 }));
    if (!bolehPantauBimbingan()) s.cakupan = "saya";
    let rows;
    try { rows = await q(SP().rpc("bimbingan_daftar", { p_jenis: JENIS, p_cakupan: s.cakupan, p_selesai: s.selesai })); }
    catch (e) { return halamanError("Tidak dapat memuat log bimbingan", pesanError(e)); }
    const pantau = s.cakupan === "semua";
    const saring = () => {
      const c = s.cari.trim().toLowerCase();
      return rows.filter((r) => !c || [r.nama, r.nim, r.pembimbing, r.judul].some((x) => String(x || "").toLowerCase().includes(c)));
    };
    const tbody = h("tbody"), pagerBox = h("div");
    function isi() {
      const fr = saring();
      const awal = (s.page - 1) * s.size;
      tbody.replaceChildren(...(fr.length ? fr.slice(awal, awal + s.size).map((r) => h("tr", null,
        h("td", null, h("a", { href: R(`/bimbingan/${r.id}`), style: { fontWeight: 700 }, text: r.nama }), h("div", { class: "muted small", text: r.nim || "—" })),
        h("td", null, badgeStatusTA(r.status)),
        h("td", { class: "small", text: pantau ? (r.pembimbing || "—") : (r.urutan_saya === 1 ? "Pembimbing utama" : "Pembimbing pendamping") }),
        h("td", { class: "num", text: r.jumlah }),
        h("td", { class: "nowrap" }, r.terakhir ? [h("div", { text: tgl(r.terakhir) }),
          h("div", { class: "small " + (r.hari_sejak > 30 ? "bad-text" : "muted"), text: r.hari_sejak === 0 ? "hari ini" : `${r.hari_sejak} hari lalu` })]
          : h("span", { class: "badge dim", text: "Belum ada" })),
        h("td", null, barProgres(r.progres)),
        h("td", { class: "num" }, r.belum_ditanggapi ? h("span", { class: "badge warn", text: r.belum_ditanggapi }) : h("span", { class: "muted", text: "0" })),
        h("td", null, h("a", { class: "btn btn-outline btn-sm", href: R(`/bimbingan/${r.id}`), text: "Buka" }))))
        : [h("tr", null, h("td", { colspan: 8, class: "muted", style: { textAlign: "center", padding: "24px" },
          text: rows.length ? "Tidak ada yang cocok dengan pencarian." : pantau ? "Belum ada skripsi dengan pembimbing." : "Anda belum tercatat sebagai pembimbing skripsi yang sedang berjalan." }))]));
      pagerBox.replaceChildren(pager(fr.length, s, isi));
    }
    function csv() {
      const esc = (v) => `"${String(v ?? "").replace(/"/g, '""')}"`;
      const head = ["NIM", "Nama", "Angkatan", "Status", "Pembimbing", "Jumlah bimbingan", "Bimbingan terakhir", "Hari sejak terakhir", "Progres (%)", "Belum ditanggapi", "Judul"];
      const lines = [head.map(esc).join(",")].concat(saring().map((r) => [r.nim, r.nama, r.angkatan, STATUS_TA[r.status] || r.status, r.pembimbing, r.jumlah,
        r.terakhir, r.hari_sejak, r.progres, r.belum_ditanggapi, r.judul].map(esc).join(",")));
      const blob = new Blob(["﻿" + lines.join("\r\n")], { type: "text/csv;charset=utf-8" });
      const a = h("a", { href: URL.createObjectURL(blob), download: `Log Bimbingan ${J.nama} ${tglLokal()}.csv` });
      document.body.append(a); a.click(); a.remove();
    }
    const total = rows.reduce((a, r) => a + Number(r.jumlah || 0), 0);
    const belum = rows.reduce((a, r) => a + Number(r.belum_ditanggapi || 0), 0);
    const diam = rows.filter((r) => r.terakhir === null || r.hari_sejak > 30).length;
    const ganti = (k, v) => { s[k] = v; s.page = 1; viewBimbingan(params); };
    tampil(
      kepala(`${J.nama} · Bimbingan`, `Log bimbingan ${J.kecil}`,
        pantau ? "Pemantauan seluruh log bimbingan (baca saja)." : "Mahasiswa mencatat bimbingan di Hub Mahasiswa; Anda menanggapi, mengubah, atau menghapus catatannya di sini.",
        bolehPantauBimbingan() ? h("div", { class: "seg-tabs", role: "tablist", style: { margin: 0 } },
          isDosen ? h("button", { type: "button", class: !pantau ? "active" : "", text: "Mahasiswa bimbingan saya", on: { click: () => ganti("cakupan", "saya") } }) : null,
          h("button", { type: "button", class: pantau ? "active" : "", text: "Semua mahasiswa", on: { click: () => ganti("cakupan", "semua") } })) : null),
      h("div", { class: "stats" },
        h("div", { class: "stat" }, h("b", { text: rows.length }), h("span", { text: pantau ? "Mahasiswa (dengan pembimbing)" : "Mahasiswa bimbingan" })),
        h("div", { class: "stat" }, h("b", { text: total }), h("span", { text: "Catatan bimbingan" })),
        h("div", { class: "stat warn" }, h("b", { text: belum }), h("span", { text: "Belum ditanggapi dosen" })),
        h("div", { class: "stat" }, h("b", { text: diam }), h("span", { text: "Belum ada / > 30 hari tanpa bimbingan" }))),
      h("div", { class: "card" },
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, pembimbing, judul…", value: s.cari, on: { input: (e) => { s.cari = e.target.value; s.page = 1; isi(); } } }),
          h("label", { class: "cek small" }, h("input", { type: "checkbox", checked: s.selesai, on: { change: (e) => ganti("selesai", e.target.checked) } }), h("span", { text: "Tampilkan yang sudah selesai/batal" })),
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh CSV", on: { click: csv } })),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Mahasiswa", "Status", pantau ? "Pembimbing" : "Peran saya", "Bimbingan", "Terakhir", "Progres", "Belum ditanggapi", ""]
            .map((x, i) => h("th", { class: i === 3 || i === 6 ? "num" : "", text: x })))), tbody)),
        pagerBox,
        h("p", { class: "muted small", style: { marginTop: "10px" }, text: "Catatan diisi mahasiswa di Hub Mahasiswa (tab Skripsi) setelah dosen pembimbing ditetapkan. Mahasiswa tidak dapat mengubah atau menghapus catatannya; dosen pembimbing dapat." })));
    isi();
  }

  async function viewBimbinganTA(taId) {
    memuat();
    let d;
    try { d = await q(SP().rpc("bimbingan_log", { p_ta: taId })); }
    catch (e) { return halamanError("Log bimbingan tidak dapat dibuka", pesanError(e), h("a", { class: "btn btn-primary", href: R("/bimbingan"), text: "Kembali" })); }
    const t = d.ta, log = d.log || [];
    const ubah = !!d.boleh_ubah;
    const muatUlang = (x) => { if (x) { d = x; gambar(); } else viewBimbinganTA(taId); };
    const wadah = h("div", { class: "log-bimbingan" });
    function formEntri(b, batal) {
      const fKe = h("input", { class: "input", type: "number", min: 1, max: 500, value: b.ke });
      const fTgl = h("input", { class: "input", type: "date", value: b.tanggal });
      const fTopik = h("input", { class: "input", maxlength: 300, value: b.topik });
      const fCat = h("textarea", { class: "input", rows: 3, maxlength: 4000, value: b.catatan || "" });
      const fLink = h("input", { class: "input", type: "url", value: b.link || "", placeholder: "https://…" });
      const fPr = h("input", { class: "input", type: "number", min: 0, max: 100, value: b.progres ?? "" });
      const simpan = h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Simpan perubahan", on: { click: async () => {
        simpan.disabled = true;
        try {
          muatUlang(await q(SP().rpc("bimbingan_ubah", { p_id: b.id, p_data: { ke: fKe.value, tanggal: fTgl.value, topik: fTopik.value, catatan: fCat.value, link: fLink.value.trim(), progres: fPr.value } })));
          toast("Catatan bimbingan diperbarui.", "ok");
        } catch (e) { toast(pesanError(e), "bad"); simpan.disabled = false; }
      } } });
      return h("div", { class: "form-grid", style: { marginTop: "10px" } },
        h("div", { class: "field" }, h("label", { text: "Bimbingan ke-" }), fKe),
        h("div", { class: "field" }, h("label", { text: "Tanggal" }), fTgl),
        h("div", { class: "field span-all" }, h("label", { text: "Topik" }), fTopik),
        h("div", { class: "field span-all" }, h("label", { text: "Catatan" }), fCat),
        h("div", { class: "field" }, h("label", { text: "Tautan dokumentasi" }), fLink),
        h("div", { class: "field" }, h("label", { text: "Progres (%)" }), fPr),
        h("div", { class: "actions end span-all" }, h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Batal", on: { click: batal } }), simpan));
    }
    function kartuEntri(b) {
      const el = h("article", { class: "card entri-bimbingan" + (b.tanggapan.length ? "" : " belum") });
      const tampilBiasa = () => {
        const fT = h("textarea", { class: "input", rows: 2, maxlength: 4000, placeholder: "Tulis tanggapan / arahan untuk mahasiswa…" });
        const kirimT = h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Kirim tanggapan", on: { click: async () => {
          if (!fT.value.trim()) return toast("Tanggapan tidak boleh kosong.", "bad");
          kirimT.disabled = true;
          try { muatUlang(await q(SP().rpc("bimbingan_tanggapi", { p_bimbingan: b.id, p_isi: fT.value }))); toast("Tanggapan terkirim.", "ok"); }
          catch (e) { toast(pesanError(e), "bad"); kirimT.disabled = false; }
        } } });
        el.replaceChildren(
          h("div", { class: "entri-kepala" },
            h("div", null, h("span", { class: "badge info", text: `Bimbingan ke-${b.ke}` }), " ", h("b", { text: tgl(b.tanggal) })),
            h("div", { class: "actions" }, barProgres(b.progres),
              ubah ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Ubah", on: { click: () => { el.replaceChildren(h("b", { text: `Ubah bimbingan ke-${b.ke}` }), formEntri(b, tampilBiasa)); } } }) : null,
              ubah ? h("button", { class: "btn btn-ghost btn-sm bad-text", type: "button", text: "Hapus", on: { click: async () => {
                if (!(await dialog({ title: `Hapus bimbingan ke-${b.ke}?`, body: `Catatan ${tgl(b.tanggal)} “${b.topik}” beserta tanggapannya akan dihapus permanen.`, ok: "Hapus", danger: true }))) return;
                try { muatUlang(await q(SP().rpc("bimbingan_hapus", { p_id: b.id }))); toast("Catatan bimbingan dihapus.", "ok"); } catch (e) { toast(pesanError(e), "bad"); }
              } } }) : null)),
          h("h3", { text: b.topik }),
          b.catatan ? h("p", { class: "pre", text: b.catatan }) : null,
          h("p", { class: "muted small" }, `Dicatat ${b.dicatat_oleh || "mahasiswa"} · ${tglJam(b.created_at)}`,
            b.diubah_dosen_at ? ` · diubah ${b.diubah_oleh || "dosen"} ${tglJam(b.diubah_dosen_at)}` : "",
            b.link ? [" · ", h("a", { href: b.link, target: "_blank", rel: "noopener noreferrer", text: "Dokumentasi ↗" })] : null),
          h("div", { class: "tanggapan" },
            b.tanggapan.length ? b.tanggapan.map((c) => kartuTanggapan(b, c)) : h("p", { class: "muted small", text: "Belum ada tanggapan dosen." }),
            ubah ? h("div", { class: "tanggapan-baru" }, fT, h("div", { class: "actions end" }, kirimT)) : null));
      };
      tampilBiasa();
      return el;
    }
    function kartuTanggapan(b, c) {
      const el = h("div", { class: "tanggapan-item" });
      const biasa = () => el.replaceChildren(
        h("div", { class: "split" }, h("b", { class: "small", text: c.dosen }),
          h("span", { class: "muted small" }, tglJam(c.created_at), c.updated_at && c.updated_at.slice(0, 16) !== c.created_at.slice(0, 16) ? " (diubah)" : "",
            c.milik_saya && ubah ? [" · ", h("a", { href: "#", text: "Ubah", on: { click: (e) => { e.preventDefault(); edit(); } } }), " · ",
              h("a", { href: "#", class: "bad-text", text: "Hapus", on: { click: async (e) => {
                e.preventDefault();
                if (!(await dialog({ title: "Hapus tanggapan ini?", ok: "Hapus", danger: true }))) return;
                try { muatUlang(await q(SP().rpc("bimbingan_tanggapan_hapus", { p_id: c.id }))); } catch (er) { toast(pesanError(er), "bad"); }
              } } })] : null)),
        h("p", { class: "pre", text: c.isi }));
      const edit = () => {
        const f = h("textarea", { class: "input", rows: 2, maxlength: 4000, value: c.isi });
        el.replaceChildren(f, h("div", { class: "actions end" }, h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Batal", on: { click: biasa } }),
          h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Simpan", on: { click: async () => {
            try { muatUlang(await q(SP().rpc("bimbingan_tanggapi", { p_bimbingan: b.id, p_isi: f.value, p_id: c.id }))); } catch (er) { toast(pesanError(er), "bad"); }
          } } })));
      };
      biasa();
      return el;
    }
    function gambar() {
      const tt = d.ta, lg = d.log || [];
      const terakhir = lg.find((b) => b.progres !== null && b.progres !== undefined);
      wadah.replaceChildren(
        h("div", { class: "grid grid-cols-2" },
          h("div", { class: "card" }, h("h2", { text: "Skripsi" }),
            h("dl", { class: "kv" },
              h("dt", { text: "Judul" }), h("dd", { text: tt.judul || "—" }),
              h("dt", { text: "Status" }), h("dd", null, badgeStatusTA(tt.status)),
              h("dt", { text: "Pembimbing" }), h("dd", null, (tt.pembimbing || []).map((p) => h("div", { text: `${p.urutan}. ${p.nama}` }))),
              h("dt", { text: "Mulai bimbingan" }), h("dd", { text: tgl(tt.tanggal_mulai) }))),
          h("div", { class: "card" }, h("h2", { text: "Ringkasan" }),
            h("dl", { class: "kv" },
              h("dt", { text: "Jumlah bimbingan" }), h("dd", { text: String(lg.length) }),
              h("dt", { text: "Terakhir" }), h("dd", { text: lg[0] ? tgl(lg.map((b) => b.tanggal).sort().pop()) : "—" }),
              h("dt", { text: "Progres terakhir" }), h("dd", null, barProgres(terakhir ? terakhir.progres : null)),
              h("dt", { text: "Belum ditanggapi" }), h("dd", { text: String(lg.filter((b) => !b.tanggapan.length).length) })),
            !ubah ? h("p", { class: "muted small", text: d.peran === "pantau" ? "Mode pemantauan (baca saja)." : "" }) : null)),
        h("h2", { style: { margin: "22px 0 10px" }, text: "Catatan bimbingan" }),
        ...(lg.length ? lg.map(kartuEntri) : [h("div", { class: "empty" }, h("p", { class: "muted", text: "Mahasiswa belum mencatat bimbingan di Hub Mahasiswa." }))]));
    }
    gambar();
    tampil(
      kembali(R("/bimbingan"), "Kembali ke daftar bimbingan"),
      kepala(`${J.nama} · Log bimbingan`, t.nama, `${t.nim || "—"}${t.angkatan ? " · angkatan " + t.angkatan : ""}`,
        isAdmin ? h("a", { class: "btn btn-outline btn-sm", href: R(`/admin/ta/${t.id}`), text: "Buka di admin" }) : null),
      wadah);
  }

  /* ================================================================ ROUTER */
  let hashSebelum = location.hash, abaikanHash = false;
  // Antrean: satu rute dirender pada satu waktu; klik cepat berpindah menu hanya merender rute terakhir.
  let ruteAntre = false, ruteJalan = false;
  async function route() {
    ruteAntre = true;
    if (ruteJalan) return;
    ruteJalan = true;
    try { while (ruteAntre) { ruteAntre = false; await routeSatu(); } }
    finally { ruteJalan = false; }
  }
  async function routeSatu() {
    ruteAktif = location.hash;
    if (abaikanHash) { abaikanHash = false; return; }
    // Perubahan belum disimpan (formulir inti atau modul KK/KP/PRGG) → konfirmasi bergaya, bukan window.confirm
    const modUbah = Object.values(modulKelompok()).find((m) => m && m.sedangMengubah());
    const jaga = ubahInti && ubahInti.aktif() ? ubahInti : modUbah ? { batal: () => modUbah.batalUbah() } : null;
    if (jaga && location.hash !== hashSebelum && jaga.simpan && (await jaga.simpan()) && !(jaga.aktif && jaga.aktif())) {
      jaga.batal();
    } else if (jaga && location.hash !== hashSebelum) {
      const pergi = await konfirmasiTinggalkan();
      if (!pergi) { abaikanHash = true; location.hash = hashSebelum; return; }
      jaga.batal();
    }
    ubahInti = null;
    hashSebelum = location.hash;
    const raw = location.hash.replace(/^#/, "") || "/";
    const [path, qs] = raw.split("?");
    let parts = path.split("/").filter(Boolean);
    // tautan lama (#/nilai/…, #/ba/…, #/rekap, #/admin) → di bawah modul skripsi
    if (["nilai", "ba", "rekap", "admin"].includes(parts[0])) { location.replace("#/skripsi/" + path.replace(/^\/+/, "") + (qs ? "?" + qs : "")); return; }
    const params = new URLSearchParams(qs || "");
    const dlg = $("#dialog");
    if (dlg.open) dlg.close();
    try {
      if (!parts.length) { renderNav("", ""); return await viewHub("modul"); }
      if (parts[0] === "eksekutif") { renderNav("", ""); return await viewHub("eksekutif"); }
      const modK = modulKelompok()[parts[0]];
      if (modK) {
        setJenis(parts[0]);
        const s = parts.slice(1);
        renderNav(parts[0], ["admin", "rekap", "tema", "peta", "monitoring"].includes(s[0]) ? s[0] : "penilaian");
        return await modK.route(s, params);
      }
      if (JENIS_V2.includes(parts[0])) {
        setJenis(parts[0]);
        const s = parts.slice(1);
        const seksi = s[0] === "admin" ? "admin" : s[0] === "rekap" ? "rekap" : s[0] === "bimbingan" ? "bimbingan" : "penilaian";
        renderNav(JENIS, seksi);
        if (!s.length) return await viewBeranda();
        if (s[0] === "nilai" && s[1]) return await viewNilai(s[1], params);
        if (s[0] === "ba" && s[1]) return await viewBA(s[1]);
        if (s[0] === "rekap") return await viewRekap();
        if (s[0] === "bimbingan" && J.bimbinganHub) return s[1] ? await viewBimbinganTA(s[1]) : await viewBimbingan(params);
        if (s[0] === "admin" && s[1] === "baru") return await viewAdminBaru();
        if (s[0] === "admin" && s[1] === "bimbingan") return await viewAdminBimbingan();
        if (s[0] === "admin" && s[1] === "pendaftaran") return await viewAdminPendaftaran(params);
        if (s[0] === "admin" && s[1] === "jadwal") return await viewAdminJadwal(params);
        if (s[0] === "admin" && s[1] === "ta" && s[2]) return await viewAdminTA(s[2]);
        if (s[0] === "admin") return await viewAdmin();
      }
      renderNav("", "");
      halamanError("Halaman tidak ditemukan", "Alamat yang Anda buka tidak tersedia.", h("a", { class: "btn btn-primary", href: "#/", text: "Ke beranda SIPINTAS" }));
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
      me = await q(SP().rpc("saya"));
    } catch (e) {
      return halamanError("Tidak dapat memuat profil", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    if (!me) {
      return halamanError("Akun belum terdaftar", `Email ${session.user.email} belum terdaftar atau tidak aktif di MyDTGD. Hubungi admin departemen.`,
        h("a", { class: "btn btn-primary", href: "../", text: "Ke portal MyDTGD" }));
    }
    isDosen = Array.isArray(me.jenis) && (me.jenis.includes("dosen") || me.jenis.includes("tamu"));
    tamuSaja = !!me.tamu && !me.superadmin && !(me.jenis || []).includes("dosen") && !JENIS_V2.some((j) => pantauOf(j));
    try {
      await muatReferensi();
      if (tamuSaja) (await q(SP().from("v_kartu_ujian").select("jenis").not("peran_saya", "is", null))).forEach((r) => jenisTamu.add(r.jenis));
    } catch (e) {
      return halamanError("Tidak dapat memuat referensi", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Muat ulang", on: { click: () => location.reload() } }));
    }
    const adaPeran = MODUL_V2.some((j) => pantauOf(j));
    const apiModul = { h, $, $$, toast, dialog, konfirmasiTinggalkan, pesanError, tampil, memuat, halamanError, kepala, kembali, pager, potong, f2, bulat2, tgl, q, SP,
      dosenList, flags: () => ({ isAdmin, isPantau, isDosen, lvl, me, modeDosen }) };
    if (window.SipintasKK) KK = window.SipintasKK(apiModul);
    if (window.SipintasPRGG) PRGG = window.SipintasPRGG(apiModul);
    if (window.SipintasKP) KP = window.SipintasKP(apiModul);
    if (window.SipintasEksekutif && me.eksekutif) EKS = window.SipintasEksekutif({ ...apiModul, cfgOf, JENIS_CFG, basi });
    try { modeDosen = isDosen && adaPeran && sessionStorage.getItem("sipintas.tampilan") === "dosen"; } catch (_) { modeDosen = false; }
    setJenis("skripsi");
    renderUser(session.user);
    $("#btnModeDosen").onclick = () => gantiMode(!modeDosen);
    $("#btnModeKembali").onclick = () => gantiMode(false);
    DB.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.replace(MyDTGD.urlPortal("./sipintas/")); });
    window.addEventListener("hashchange", route);
    route();
  }

  /* ---------------------------------------------------------------- Tab rapi: menu "Lainnya" (17 Des 2026)
   * Semua baris tab `.tabs` (KP, KK, PRGG, skripsi, …) tidak lagi memakai scroll bar horizontal: tab yang tidak muat
   * dipindah ke tombol "Lainnya ▾" di ujung kanan. Tab aktif selalu tetap terlihat. Tab asli hanya disembunyikan,
   * jadi klik di menu menjalankan handler tab yang sama (kode modul tidak perlu diubah). */
  function rapikanTab(el) {
    if (el.dataset.rapi) return;
    el.dataset.rapi = "1";
    const btn = h("button", { type: "button", class: "tabs-lain-btn", "aria-haspopup": "menu", "aria-expanded": "false" },
      h("span", { class: "tabs-lain-teks", text: "Lainnya" }),
      h("span", { class: "tabs-lain-caret", "aria-hidden": "true" }));
    const menu = h("div", { class: "tabs-lain-menu", role: "menu", hidden: true });
    const lain = h("div", { class: "tabs-lain", hidden: true }, btn, menu);
    el.append(lain);
    const item = () => [...el.children].filter((c) => c !== lain);
    const aktifkah = (c) => c.classList.contains("active") || c.getAttribute("aria-selected") === "true";
    const tutup = () => { menu.hidden = true; btn.setAttribute("aria-expanded", "false"); };
    let antre = 0, sibuk = false;

    function tata() {
      antre = 0; sibuk = true;
      try {
        const semua = item();
        semua.forEach((c) => { c.style.display = ""; c.removeAttribute("data-lain"); });
        lain.hidden = true;
        if (!el.clientWidth || el.scrollWidth <= el.clientWidth + 1) { tutup(); return; }
        lain.hidden = false;
        const gap = parseFloat(getComputedStyle(el).columnGap) || 0;
        const muat = el.clientWidth - lain.offsetWidth - gap;
        const lebar = semua.map((c) => c.offsetWidth + gap);
        const tampil = [];
        let jumlah = 0;
        for (let i = 0; i < semua.length; i++) { if (jumlah + lebar[i] > muat) break; jumlah += lebar[i]; tampil.push(i); }
        const ia = semua.findIndex(aktifkah);
        if (ia >= 0 && !tampil.includes(ia)) {       // tab aktif ada di luar → geser tab terakhir yang tampil ke menu
          while (tampil.length && jumlah + lebar[ia] > muat) jumlah -= lebar[tampil.pop()];
          tampil.push(ia);
        }
        const sembunyi = semua.filter((_, i) => !tampil.includes(i));
        sembunyi.forEach((c) => { c.style.display = "none"; c.setAttribute("data-lain", ""); });
        const adaAktif = sembunyi.some(aktifkah);
        btn.classList.toggle("active", adaAktif);
        btn.querySelector(".tabs-lain-teks").textContent = `Lainnya (${sembunyi.length})`;
        menu.replaceChildren(...sembunyi.map((c) => h("button", { type: "button", role: "menuitem",
          class: "tabs-lain-item" + (aktifkah(c) ? " active" : ""),
          on: { click: () => { tutup(); c.click(); } } }, ...[...c.childNodes].map((x) => x.cloneNode(true)))));   // ikut lencana jumlah
      } finally { sibuk = false; }
    }
    const jadwal = () => { if (!antre) antre = requestAnimationFrame(tata); };
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      const buka = menu.hidden;
      menu.hidden = !buka; btn.setAttribute("aria-expanded", String(buka));
      if (buka) { const r = btn.getBoundingClientRect(); menu.classList.toggle("ke-kiri", r.right < 260); menu.querySelector(".tabs-lain-item")?.focus(); }
    });
    menu.addEventListener("keydown", (e) => {
      const xs = [...menu.querySelectorAll(".tabs-lain-item")], i = xs.indexOf(document.activeElement);
      if (e.key === "ArrowDown") { e.preventDefault(); xs[(i + 1) % xs.length]?.focus(); }
      if (e.key === "ArrowUp") { e.preventDefault(); xs[(i - 1 + xs.length) % xs.length]?.focus(); }
      if (e.key === "Escape") { tutup(); btn.focus(); }
    });
    document.addEventListener("click", (e) => { if (!lain.contains(e.target)) tutup(); });
    if (window.ResizeObserver) new ResizeObserver(jadwal).observe(el);
    else window.addEventListener("resize", jadwal);
    new MutationObserver((ms) => { if (!sibuk && ms.some((m) => !lain.contains(m.target))) jadwal(); })
      .observe(el, { childList: true, subtree: true, attributes: true, attributeFilter: ["class", "aria-selected"], characterData: true });
    jadwal();
  }
  function amatiTab() {
    $$(".tabs").forEach(rapikanTab);
    new MutationObserver((ms) => {
      for (const m of ms) for (const n of m.addedNodes) {
        if (n.nodeType !== 1) continue;
        if (n.classList.contains("tabs")) rapikanTab(n);
        n.querySelectorAll?.(".tabs").forEach(rapikanTab);
      }
    }).observe(document.body, { childList: true, subtree: true });
  }

  document.addEventListener("DOMContentLoaded", amatiTab);
  document.addEventListener("DOMContentLoaded", boot);
})();
