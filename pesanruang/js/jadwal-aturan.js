/* ==========================================================================
   Simulasi Jadwal — mesin aturan (tanpa DOM; dipakai halaman jadwal.html dan uji Node)
   --------------------------------------------------------------------------
   Aturan yang sama ditegakkan di database saat simulasi difinalkan
   (private.jd_periksa & private.jd_periksa_ujian, migrasi 20270101000300). Ubah keduanya bersama-sama;
   supabase/tests/uji_jadwal_aturan.js membandingkan hasil keduanya pada jadwal acak.

   Blok  = satu pertemuan mingguan satu kelas. Kunci blok = "<id kelas>:<pertemuan ke>".
   Posisi = { h: hari 1–6, s: slot awal 1–12, r: kunci ruang | null, a: kode ruang briefing | null, k: terkunci }
   Kunci ruang: "D:III.1" = ruang departemen (Pesan Ruang), "L:<uuid>" = ruang di luar departemen (SGLC, lapangan).

   Semua aturan ada di daftar ATURAN, urut dari yang didahulukan. Tingkatnya diatur per semester (Aturan jadwal):
     3 wajib       merah, harus beres atau "dibolehkan" dengan alasan sebelum final
     2 diutamakan  kuning, tidak menghalangi
     1 imbauan     biru, tidak menghalangi
     0 tidak diperiksa
   Pengaturan semester (jd_semester.aturan):
     { bracket: [{mk, hari:[1,3], sesi:1, mulai:"07:00"}], iup: false,      jadwal pasti MK bersama FT (mulai null = jam slot departemen)
       kosong:  [{hari:5, mulai:"09:00", selesai:"11:00", ket}],            jam yang dianjurkan kosong
       ruang:   {"III.3": ["S2","MBR","S3","IUP"]},                         ruang prioritas program
       tingkat: {"ulang": 2, …} }
   ========================================================================== */
(function (root, pabrik) {
  if (typeof module === "object" && module.exports) module.exports = pabrik();
  else root.JadwalAturan = pabrik();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  const HARI = ["", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"];
  const JEDA_SIANG = 6;                                   // blok tidak boleh melewati batas slot 6 → 7 (12.20–13.00)
  const pilihan = (sifat) => sifat === "P" || sifat === "PW";
  const jam = (t) => String(t).slice(0, 5).replace(":", ".");
  const kohorMk = (m) => `${m.program}|${m.ke || 0}`;
  const iris = (a, b) => a.some((x) => b.includes(x));
  const samaNama = (a, b) => String(a).trim().toLowerCase() === String(b).trim().toLowerCase();
  const PROGRAM_NAMA = { S1: "S1", IUP: "IUP", S2: "S2", MBR: "S2 MBR", S3: "S3" };
  /** ["a", "b", "c"] → "a, b, dan c"; kata sambung kosong → "a, b, c". */
  const daftar = (xs, akhir = "dan") => (xs.length < 2 || !akhir ? xs.join(", ") : `${xs.slice(0, -1).join(", ")}${xs.length > 2 ? "," : ""} ${akhir} ${xs[xs.length - 1]}`);

  /* ------------------------------------------------------------------ daftar aturan, urut prioritas
     tk = tingkat bawaan; tetap = selalu wajib; izin = boleh dikecualikan dengan alasan bila tingkatnya wajib. Awalan u_ = aturan ujian. */
  const ATURAN = [
    { id: "dosen", tk: 3, tetap: true, izin: true, label: "Dosen", nama: "Dosen tidak mengajar dua kelas bersamaan" },
    { id: "mahasiswa", tk: 3, tetap: true, izin: true, label: "Mahasiswa", nama: "Mahasiswa seangkatan tidak punya dua MK wajib bersamaan" },
    { id: "ruang", tk: 3, tetap: true, label: "Ruang", nama: "Satu ruang dipakai satu kelas" },
    { id: "jam", tk: 3, tetap: true, label: "Jam", nama: "Salat Jumat dan jeda siang tidak dipakai" },
    { id: "bracket", tk: 3, izin: true, label: "Jadwal FT", nama: "MK bersama FT mengikuti jadwal pasti fakultas" },
    { id: "jatah", tk: 3, label: "Jatah ruang", nama: "Ruang SGLC dipakai sesuai jatah waktunya" },
    { id: "pilihanwajib", tk: 3, izin: true, label: "Pilihan & wajib", nama: "MK pilihan tidak bersamaan dengan MK wajib seangkatan" },
    { id: "kapasitas", tk: 3, izin: true, label: "Kapasitas", nama: "Kuota kelas teori muat di ruangnya" },
    { id: "ulang", tk: 2, izin: true, label: "Mengulang", nama: "MK wajib bisa diulang mahasiswa semester di atasnya" },
    { id: "lintas", tk: 2, izin: true, label: "Lintas semester", nama: "MK pilihan bisa diambil mahasiswa semester lain (semester 5 ke atas)" },
    { id: "pilihan", tk: 2, izin: true, label: "MK pilihan", nama: "MK pilihan seangkatan tidak saling bersamaan" },
    { id: "jambracket", tk: 2, izin: true, label: "Jam MK FT", nama: "Jam MK bersama FT tidak dipakai MK lain seangkatan" },
    { id: "tanparuang", tk: 2, izin: true, label: "Tanpa ruang", nama: "Semua pertemuan punya ruang" },
    { id: "kapasitasprak", tk: 2, izin: true, label: "Kapasitas", nama: "Kuota kelas praktikum muat di ruangnya" },
    { id: "maksmhs", tk: 2, izin: true, label: "Kelas sehari", nama: "Mahasiswa sekelas tidak melebihi batas kelas per hari" },
    { id: "jedamhs", tk: 2, izin: true, label: "Jeda", nama: "Mahasiswa sekelas punya jeda di antara dua kelas" },
    { id: "ruangbriefing", tk: 2, izin: true, label: "Ruang briefing", nama: "Ruang briefing praktikum tidak dipakai kuliah" },
    { id: "sglc", tk: 2, izin: true, label: "SGLC", nama: "Kuliah di SGLC dan di departemen sesuai daftarnya" },
    { id: "jamkosong", tk: 1, izin: true, label: "Jam kosong", nama: "Jam yang dianjurkan kosong tidak dipakai kuliah" },
    { id: "ruangprioritas", tk: 1, izin: true, label: "Ruang prioritas", nama: "Ruang prioritas dipakai program yang diutamakan" },
    { id: "maksdosen", tk: 1, izin: true, label: "Mengajar sehari", nama: "Dosen tidak melebihi batas kelas per hari" },
    { id: "jedadosen", tk: 1, izin: true, label: "Jeda dosen", nama: "Dosen punya jeda di antara dua kelas" },
    { id: "jenisruang", tk: 1, izin: true, label: "Jenis ruang", nama: "Teori di ruang kelas, praktikum di laboratorium" },
    { id: "u_mahasiswa", tk: 3, tetap: true, izin: true, label: "Mahasiswa", nama: "Satu angkatan tidak punya dua ujian bersamaan" },
    { id: "u_ruang", tk: 3, tetap: true, label: "Ruang", nama: "Satu ruang dipakai satu ujian" },
    { id: "u_libur", tk: 3, tetap: true, label: "Tanggal", nama: "Ujian tidak di hari libur atau di luar masa ujian" },
    { id: "u_jam", tk: 3, tetap: true, label: "Jam", nama: "Ujian tidak di waktu salat Jumat" },
    { id: "u_kapasitas", tk: 3, izin: true, label: "Kapasitas", nama: "Peserta muat di ruang ujian" },
    { id: "u_ulang", tk: 2, izin: true, label: "Mengulang", nama: "Ujian MK yang diulang tidak bersamaan dengan ujian MK wajib semester di atasnya" },
    { id: "u_lintas", tk: 2, izin: true, label: "Lintas semester", nama: "Ujian MK pilihan tidak bersamaan dengan ujian MK wajib semester lain" },
    { id: "u_padat", tk: 2, izin: true, label: "Padat", nama: "Ujian satu angkatan tidak melebihi batas per hari" },
    { id: "u_dosen", tk: 2, izin: true, label: "Dosen", nama: "Dosen tidak punya dua ujian bersamaan" },
    { id: "u_tanparuang", tk: 2, izin: true, label: "Tanpa ruang", nama: "Semua ujian punya ruang" },
  ];
  const PETA_ATURAN = new Map(ATURAN.map((a, i) => [a.id, { ...a, urut: i }]));
  /** sglc: kuliah teori S1 yang diadakan di SGLC = semua MK semester tertentu + MK yang disebut namanya; yang lain di departemen. briefing: kode ruang yang disisihkan untuk briefing praktikum. */
  const diSglc = (atur, m) => m.program === "S1" && (atur.sglc.semester.includes(m.ke) || atur.sglc.mk.some((x) => samaNama(x, m.nama)));
  /** Praktikum yang dikerjakan di lapangan (dikenali dari namanya), bukan di laboratorium. Briefing-nya di jam pertama. */
  const keLapangan = (b) => b.jenis === "praktikum" && /terestris|gnss|hidrografi|topografi|lapangan/i.test(b.judul);
  /** istirahat: batas kelas per hari untuk satu kelompok mahasiswa dan satu dosen, dan jeda minimal (menit) di antara dua kelas. Istirahat siang 12.20–13.00 (40 menit) dihitung sebagai jeda. */
  const ISTIRAHAT = { maks: 3, maks_dosen: 3, jeda: 40 };
  const lengkapiAturan = (a) => ({ bracket: [], iup: false, kosong: [], ruang: {}, briefing: [], sglc: { semester: [1, 2], mk: [] }, ...(a || {}), istirahat: { ...ISTIRAHAT, ...((a && a.istirahat) || {}) }, tingkat: { ...Object.fromEntries(ATURAN.map((x) => [x.id, x.tk])), ...((a || {}).tingkat || {}) } });
  const tingkat = (atur, id) => (PETA_ATURAN.get(id).tetap ? 3 : atur.tingkat[id]);
  /** Jadwal pasti fakultas untuk satu MK (menurut nama di SIPORTO), atau null. Berlaku untuk S1 reguler, dan IUP bila dinyalakan. */
  const cariBracket = (atur, m) => (m.program === "S1" || (m.program === "IUP" && atur.iup) ? atur.bracket.find((b) => samaNama(b.mk, m.nama)) || null : null);

  /** Siapkan konteks dari data RPC jd_data: peta MK, kelas, dosen, ruang, dan seluruh blok. */
  function siapkan(D) {
    const atur = lengkapiAturan(D.semester.aturan);
    const mk = new Map(D.mk.map((m) => [m.id, m]));
    D.mk.forEach((m) => { m.bracket = cariBracket(atur, m); m.sglc = diSglc(atur, m); });
    const dosen = new Map(D.dosen.map((d) => [d.id, d]));
    const ruang = new Map();
    D.ruang.forEach((r) => ruang.set("D:" + r.kode, { kunci: "D:" + r.kode, kode: r.kode, nama: r.nama, kapasitas: r.kapasitas, kelompok: r.kelompok, bebas: !!r.bebas, jatah: null, luar: false, aktif: r.aktif !== false, briefing: atur.briefing.includes(r.kode),
      prioritas: atur.ruang[r.kode] && atur.ruang[r.kode].length ? atur.ruang[r.kode] : null }));
    D.ruang_luar.forEach((r) => ruang.set("L:" + r.id, { kunci: "L:" + r.id, id: r.id, nama: r.nama, lengkap: r.gedung === "Luar ruang" || r.nama.toLowerCase().includes(r.gedung.toLowerCase()) ? r.nama : `${r.gedung} ${r.nama}`, kapasitas: r.kapasitas, kelompok: "luar", gedung: r.gedung, bebas: !!r.bebas,
      jatah: r.jatah && r.jatah.length ? new Set(r.jatah) : null, luar: true, aktif: true, prioritas: null }));

    // jumlah kelas sejenis per MK, dan label kelas dasar tiap angkatan (label teori pada MK yang dibuka ≥ 2 kelas)
    const sejenis = new Map(), dasar = new Map();
    D.kelas.forEach((k) => sejenis.set(k.mk + k.jenis, (sejenis.get(k.mk + k.jenis) || 0) + 1));
    D.kelas.forEach((k) => {
      if (k.jenis !== "teori" || sejenis.get(k.mk + k.jenis) < 2) return;
      const g = kohorMk(mk.get(k.mk));
      if (!dasar.has(g)) dasar.set(g, new Set());
      dasar.get(g).add(k.label);
    });
    const kelas = new Map(), blok = new Map();
    D.kelas.forEach((k) => {
      const m = mk.get(k.mk), g = kohorMk(m);
      // kelompok mahasiswa: diatur sendiri → itu; satu-satunya kelas → semua; label dasar angkatan → label itu; lainnya (mis. 3C praktikum) → campuran = semua
      const kel = k.peserta && k.peserta.length ? k.peserta.slice()
        : sejenis.get(k.mk + k.jenis) === 1 ? null
        : dasar.has(g) && dasar.get(g).has(k.label) ? [k.label] : null;
      const info = { ...k, m, kohor: g, kel };
      kelas.set(k.id, info);
      k.pola.forEach((lama, i) => {
        const key = `${k.id}:${i + 1}`;
        blok.set(key, { key, kelas: k.id, ke: i + 1, lama, mk: k.mk, m, jenis: k.jenis, kohor: g, kel, sifat: m.sifat || "W", dosen: k.dosen, kuota: k.kuota, judul: k.judul, label: k.label });
      });
    });

    // kelompok mahasiswa tiap blok ("S1|6|A"): dihitung sendiri-sendiri untuk batas kelas per hari
    blok.forEach((b) => { b.grup = (b.kel || (dasar.has(b.kohor) ? [...dasar.get(b.kohor)] : [""])).map((l) => `${b.kohor}|${l}`); });

    // jam MK bersama FT per angkatan: hari x 10 + sesi → nama MK. Hanya angkatan yang semester ini memang punya MK itu.
    const jamBracket = new Map();
    D.mk.forEach((m) => { if (!m.bracket) return; const g = kohorMk(m); if (!jamBracket.has(g)) jamBracket.set(g, new Map()); m.bracket.hari.forEach((h) => { const k = h * 10 + m.bracket.sesi, t = jamBracket.get(g); t.set(k, [...(t.get(k) || []), m.nama]); }); });
    // slot yang beririsan dengan jam yang dianjurkan kosong: hari x 100 + slot → barisnya
    const kosong = new Map();
    atur.kosong.forEach((w) => D.slot.forEach((s) => { const k = w.hari * 100 + s.no; if (s.mulai < w.selesai && s.selesai > w.mulai && !kosong.has(k)) kosong.set(k, w); }));

    const K = { D, atur, tk: (id) => tingkat(atur, id), mk, dosen, ruang, kelas, blok, dasar, jamBracket, kosong, tutup: new Set(D.semester.slot_tutup || []), slot: D.slot };
    susunLintas(K, sejenis);
    return K;
  }

  /* ------------------------------------------------------------------ MK yang diambil mahasiswa semester lain
     Satu "jalur" = satu MK (kelas teori atau praktikumnya) × satu kelompok mahasiswa semester lain (mis. 4A mengulang Fisika II).
     Jalur terbuka selama ada satu kelas MK itu yang tidak bersamaan dengan MK wajib kelompok tersebut.
       ulang   MK wajib, kelompok semester di atasnya;   lintas  MK pilihan, kelompok lain sama-sama semester 5 ke atas;
       null    MK pilihan untuk angkatannya sendiri: hanya ditampilkan di tabel, masalahnya sudah dihitung per pasang (pilihanwajib). */
  function susunLintas(K) {
    const kelompok = new Map(), wajib = (b) => !pilihan(b.sifat);                 // kohor → { m, label: [A, B] | [""] }
    K.D.mk.forEach((m) => { const g = kohorMk(m); if (m.ke && !kelompok.has(g)) kelompok.set(g, { m, label: K.dasar.has(g) ? [...K.dasar.get(g)].sort() : [""] }); });
    const perMk = new Map();
    K.kelas.forEach((k) => { if (!k.m.ke) return; const id = `${k.mk}|${k.jenis}`; if (!perMk.has(id)) perMk.set(id, { m: k.m, jenis: k.jenis, kelas: [] }); perMk.get(id).kelas.push({ label: k.label, blok: k.pola.map((_, i) => `${k.id}:${i + 1}`) }); });
    K.jalur = []; K.jalurBlok = new Map();
    perMk.forEach((x, id) => {
      x.kelas.sort((a, b) => (a.label < b.label ? -1 : 1));
      kelompok.forEach((g, kohor) => {
        if (g.m.program !== x.m.program) return;
        const pil = pilihan(x.m.sifat || "W"), sama = g.m.ke === x.m.ke, aturan = pil ? (!sama && Math.min(g.m.ke, x.m.ke) >= 5 ? "lintas" : null) : g.m.ke > x.m.ke ? "ulang" : null;
        if (!aturan && !(pil && sama)) return;
        g.label.forEach((label) => {
          const lawan = [...K.blok.values()].filter((b) => b.kohor === kohor && wajib(b) && (!label || !b.kel || b.kel.includes(label))).map((b) => b.key);
          const j = { id: `${aturan}|${id}|${g.m.program}|${g.m.ke}|${label}`, aturan, m: x.m, jenis: x.jenis, kelas: x.kelas, kohor, ke: g.m.ke, label, lawan,
            kolom: g.m.program === "S1" ? `${g.m.ke}${label}` : g.m.program === "IUP" ? `${g.m.ke}${label || "IUP"}` : `smt ${g.m.ke}${label}`, nama: g.m.program === "S1" && label ? `${g.m.ke}${label}` : g.m.program === "IUP" ? `${g.m.ke}${label || "IUP"}` : `${g.m.program === "S1" ? "" : `${PROGRAM_NAMA[g.m.program]} `}semester ${g.m.ke}${label}` };
          K.jalur.push(j);
          if (!aturan) return;
          [...x.kelas.flatMap((c) => c.blok), ...lawan].forEach((k) => { if (!K.jalurBlok.has(k)) K.jalurBlok.set(k, []); K.jalurBlok.get(k).push(j); });
        });
      });
    });
  }
  /** Nilai satu jalur. letak(kunci blok) → posisi | undefined. Kelas yang belum dijadwalkan dianggap masih bisa. */
  function nilaiJalur(K, j, letak) {
    const lawan = j.lawan.map((k) => [k, letak(k)]).filter(([, p]) => p);
    return j.kelas.map((c) => {
      let n = 0;
      for (const k of c.blok) { const p = letak(k); if (!p) continue; n++; const x = lawan.find(([w, q]) => bertemu(p, K.blok.get(k).lama, q, K.blok.get(w).lama)); if (x) return { label: c.label, bisa: false, blok: k, lawan: x[0] }; }
      return { label: c.label, bisa: true, belum: n < c.blok.length };
    });
  }
  function masalahJalur(K, j, letak) {
    const tk = j.aturan ? K.tk(j.aturan) : 0; if (!tk) return null;
    const xs = nilaiJalur(K, j, letak); if (xs.some((x) => x.bisa)) return null;
    const prak = j.jenis === "praktikum" && !/^praktikum\b/i.test(j.m.nama) ? "praktikum " : "", di = (x) => { const b = K.blok.get(x.lawan), q = letak(x.lawan); return `${b.judul} (${HARI[q.h]} ${jamBlok(K, b, q)})`; };
    const sebab = xs.length === 1 ? `bersamaan dengan ${di(xs[0])}` : xs.map((x) => `kelas ${x.label} bersamaan dengan ${di(x)}`).join(", ");
    return { jenis: j.aturan, tk, keras: tk === 3, a: xs[0].blok, b: xs[0].lawan, blok: xs.map((x) => x.blok), kunci: j.id,
      teks: j.aturan === "ulang" ? `Mahasiswa ${j.nama} tidak bisa mengulang ${prak}${j.m.nama}: ${sebab}.` : `Mahasiswa ${j.nama} tidak bisa mengambil MK pilihan ${prak}${j.m.nama} (semester ${j.m.ke}): ${sebab}.` };
  }
  /** Seluruh jalur beserta kelas yang masih bisa diambil, untuk tabel "MK yang bisa diulang". */
  const daftarJalur = (K, pos) => K.jalur.map((j) => ({ ...j, hasil: nilaiJalur(K, j, (k) => pos.get(k)) }));

  /* ------------------------------------------------------------------ teks */
  const rentangJam = (K, s, lama) => `${jam(K.slot[s - 1].mulai)}–${jam(K.slot[s + lama - 2].selesai)}`;
  const tambahMenit = (t, n) => { const m = Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5)) + n; return `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`; };
  const dalamBracket = (b, p) => { const w = b.m.bracket; return !!w && w.hari.includes(p.h) && p.s > (w.sesi - 1) * 3 && p.s + b.lama - 1 <= w.sesi * 3; };
  /** Jam nyata satu blok [mulai, selesai]. MK bersama FT memakai jam fakultas (mis. 07.00–09.30), bukan jam slot departemen. */
  function waktuBlok(K, b, p) {
    if (dalamBracket(b, p) && b.m.bracket.mulai) { const a = tambahMenit(b.m.bracket.mulai, (p.s - (b.m.bracket.sesi - 1) * 3 - 1) * 50); return [a, tambahMenit(a, b.lama * 50)]; }
    return [K.slot[p.s - 1].mulai, K.slot[Math.min(p.s + b.lama - 2, 11)].selesai];
  }
  const jamBlok = (K, b, p) => waktuBlok(K, b, p).map(jam).join("–");
  /** "Senin atau Rabu sesi 1 (07.00–09.30)": satu sesi = 3 x 50 menit. */
  const teksBracket = (w) => `${daftar(w.hari.map((h) => HARI[h]), "atau")} sesi ${w.sesi}${w.mulai ? ` (${jam(w.mulai)}–${jam(tambahMenit(w.mulai, 150))})` : ""}`;
  /** ["S2","MBR","S3","IUP"] → "S2, S3, dan IUP" (S2 sudah mencakup MBR bila keduanya ada). */
  const teksProgram = (xs, akhir) => daftar(["S1", "S2", "MBR", "S3", "IUP"].filter((p) => xs.includes(p) && !(p === "MBR" && xs.includes("S2"))).map((p) => PROGRAM_NAMA[p]), akhir);
  const namaRuang = (K, r) => { if (!r) return "tanpa ruang"; const x = K.ruang.get(r); return x ? x.lengkap || x.nama : r.slice(2); };
  const kodeDosen = (K, id) => { const d = K.dosen.get(id); return d ? d.kode || d.nama.split(" ")[0] : "?"; };
  /** Nama kelompok mahasiswa satu blok: "4A", "4 (semua kelas)", "S2". */
  function namaKelompok(b) {
    const p = b.m.program, smt = b.m.ke ? (p === "S1" || p === "IUP" ? String(b.m.ke) : ` smt ${b.m.ke}`) : "";
    if (p === "IUP") return `${smt}IUP`;
    if (p !== "S1") return (p === "MBR" ? "S2 MBR" : p) + smt;
    return b.kel ? b.kel.map((l) => smt + l).join(" & ") : `semester ${smt}`;
  }

  /* ------------------------------------------------------------------ pemeriksaan satu blok */
  function sendiri(K, b, p) {
    const out = [], r = p.r ? K.ruang.get(p.r) : null, akhir = p.s + b.lama - 1, nama = r && (r.lengkap || r.nama);
    const tambah = (jenis, teks, ekor = "") => { const tk = K.tk(jenis); if (tk) out.push({ jenis, tk, keras: tk === 3, a: b.key, kunci: `${jenis}|${b.key}${ekor}`, teks }); };
    if (akhir > 12 || (p.s <= JEDA_SIANG && akhir > JEDA_SIANG)) tambah("jam", akhir > 12 ? "Melewati jam terakhir (18.05)." : "Memotong jeda siang (12.20–13.00).");
    else for (let s = p.s; s <= akhir; s++) if (K.tutup.has(p.h * 100 + s)) { tambah("jam", `${HARI[p.h]} ${rentangJam(K, s, 1)} ditutup${p.h === 5 ? " (salat Jumat)" : ""}.`); break; }
    if (b.m.bracket) { if (!dalamBracket(b, p)) tambah("bracket", `Jadwal pasti fakultas untuk ${b.m.bracket.mk}: ${teksBracket(b.m.bracket)}.`); } else {
      const jb = K.jamBracket.get(b.kohor);
      if (jb) for (let n = Math.ceil(p.s / 3); n <= Math.min(4, Math.ceil(akhir / 3)); n++) if (jb.has(p.h * 10 + n)) { tambah("jambracket", `${HARI[p.h]} sesi ${n} dipakai MK bersama FT semester ${b.m.ke} (${daftar(jb.get(p.h * 10 + n))}).`); break; }
      for (let s = p.s; s <= Math.min(akhir, 12); s++) { const w = K.kosong.get(p.h * 100 + s); if (w) { tambah("jamkosong", `${HARI[w.hari]} ${jam(w.mulai)}–${jam(w.selesai)} dianjurkan kosong${w.ket ? ` untuk ${w.ket}` : ""}.`); break; } }
    }
    if (!r) tambah("tanparuang", "Belum ada ruang.");
    if (r) {
      if (r.jatah) for (let s = p.s; s <= Math.min(akhir, 12); s++) if (!r.jatah.has(p.h * 10 + Math.ceil(s / 3))) { tambah("jatah", `${nama} tidak dijatah untuk ${HARI[p.h]} sesi ${Math.ceil(s / 3)}.`); break; }
      if (r.kapasitas != null && b.kuota > r.kapasitas) tambah(b.jenis === "teori" ? "kapasitas" : "kapasitasprak", `Kuota ${b.kuota} melebihi kapasitas ${nama} (${r.kapasitas}).`, `|${p.r}`);
      if (r.prioritas && !r.prioritas.includes(b.m.program)) tambah("ruangprioritas", `${nama} diprioritaskan untuk ${teksProgram(r.prioritas)}.`);
      if (b.jenis === "praktikum" && (r.kelompok === "kuliah" || r.kelompok === "sidang")) tambah("jenisruang", `Praktikum ditempatkan di ruang kuliah/sidang (${nama}).`);
      if (b.jenis === "teori" && r.kelompok === "lab") tambah("jenisruang", `Kuliah teori ditempatkan di laboratorium (${nama}).`);
      if (b.jenis === "teori" && r.briefing) tambah("ruangbriefing", `${nama} disisihkan untuk briefing praktikum sebelum ke lapangan.`);
      if (b.jenis === "teori" && b.m.program === "S1" && (b.m.sglc ? !r.luar : r.luar && r.gedung !== "Luar ruang")) tambah("sglc", `${b.m.nama} kuliahnya di ${b.m.sglc ? "SGLC" : "departemen"}, bukan di ${nama}.`);
    }
    return out;
  }

  /* ------------------------------------------------------------------ pemeriksaan dua blok */
  const bertemu = (p, lp, q, lq) => p.h === q.h && p.s < q.s + lq && q.s < p.s + lp;
  /** Pemakaian ruang satu blok: ruang utama selama blok, ruang briefing (praktikum) hanya slot pertama. */
  const pakai = (b, p) => [p.r && [p.r, p.s, b.lama], p.a && ["D:" + p.a, p.s, 1]].filter(Boolean);

  const menit = (t) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5));
  /** Dua kelas sehari yang tidak bersamaan: apakah mahasiswa atau dosennya langsung pindah tanpa jeda. Dua pertemuan dari kelas yang sama dianggap satu kelas panjang. */
  function tanpaJeda(K, x, px, y, py) {
    const min = K.atur.istirahat.jeda, tm = K.tk("jedamhs"), td = K.tk("jedadosen");
    if (!min || (!tm && !td) || x.kelas === y.kelas) return [];
    const [a, pa, b, pb] = px.s < py.s ? [x, px, y, py] : [y, py, x, px];
    if (!a.m.bracket && !b.m.bracket && (pb.s - pa.s - a.lama) * 50 >= min) return [];
    const mhs = tm && a.kohor === b.kohor && !(a.mk === b.mk && a.jenis === b.jenis) && (!a.kel || !b.kel || iris(a.kel, b.kel)), sama = td ? a.dosen.filter((d) => b.dosen.includes(d)) : [];
    if (!mhs && !sama.length) return [];
    const [wa, wb] = [waktuBlok(K, a, pa), waktuBlok(K, b, pb)]; if (menit(wb[0]) - menit(wa[1]) >= min) return [];
    const [k1, k2] = a.key < b.key ? [a.key, b.key] : [b.key, a.key], kunci = `${k1}|${k2}`, urut = `${a.judul} (${HARI[pa.h]} ${wa.map(jam).join("–")}) lalu ${b.judul} (${wb.map(jam).join("–")})`, out = [];
    if (mhs) out.push({ jenis: "jedamhs", tk: tm, keras: tm === 3, a: k1, b: k2, kunci: `jedamhs|${kunci}`, teks: `Mahasiswa ${namaKelompok(a.kel ? a : b)} tidak punya jeda: ${urut}.` });
    if (sama.length) out.push({ jenis: "jedadosen", tk: td, keras: td === 3, a: k1, b: k2, kunci: `jedadosen|${kunci}`, teks: `Dosen ${sama.map((d) => kodeDosen(K, d)).join(", ")} mengajar tanpa jeda: ${urut}.` });
    return out;
  }
  /** Masalah "lebih dari batas per hari". per = Map "G|<grup>" atau "D|<dosen>" → Map kelas → [kunci blok] pada hari h. Kelas (bukan pertemuan) yang dihitung. */
  function lebihSehari(K, per, h) {
    const out = [], { maks, maks_dosen: maksD } = K.atur.istirahat, tm = K.tk("maksmhs"), td = K.tk("maksdosen"), kohor = new Map();
    const nama = (ks) => daftar([...ks.values()].map((xs) => K.blok.get(xs[0]).judul));
    per.forEach((ks, g) => {
      if (g[0] === "G") { if (tm && ks.size > maks) { const i = g.lastIndexOf("|"), k = g.slice(2, i); if (!kohor.has(k)) kohor.set(k, []); kohor.get(k).push([g.slice(i + 1), ks]); } return; }
      if (td && ks.size > maksD) out.push({ jenis: "maksdosen", tk: td, keras: td === 3, a: null, b: null, blok: [...ks.values()].flat(), kunci: `maksdosen|${g.slice(2)}|${h}`, teks: `${kodeDosen(K, g.slice(2))} mengajar ${ks.size} kelas hari ${HARI[h]} (batas ${maksD}): ${nama(ks)}.` });
    });
    kohor.forEach((xs, k) => {
      const [, ks] = xs.slice().sort((a, b) => b[1].size - a[1].size)[0], m = K.blok.get([...ks.values()][0][0]).m, semua = K.dasar.has(k) ? K.dasar.get(k).size : 1;
      out.push({ jenis: "maksmhs", tk: tm, keras: tm === 3, a: null, b: null, blok: [...new Set(xs.flatMap(([, z]) => [...z.values()].flat()))], kunci: `maksmhs|${k}|${h}`,
        teks: `Mahasiswa ${namaKelompok({ m, kel: xs.length < semua ? xs.map((z) => z[0]).sort() : null })} punya ${ks.size} kelas hari ${HARI[h]} (batas ${maks}): ${nama(ks)}.` });
    });
    return out;
  }
  const catatHarian = (per, g, b) => { if (!per.has(g)) per.set(g, new Map()); const m = per.get(g); if (!m.has(b.kelas)) m.set(b.kelas, []); m.get(b.kelas).push(b.key); };

  function pasangan(K, x, px, y, py) {
    if (px.h !== py.h) return [];
    if (!bertemu(px, x.lama, py, y.lama)) return tanpaJeda(K, x, px, y, py);
    const [a, pa, b, pb] = x.key < y.key ? [x, px, y, py] : [y, py, x, px];
    const out = [], kunci = `${a.key}|${b.key}`;
    const di = (q, pq) => `${q.judul} (${HARI[pq.h]} ${jamBlok(K, q, pq)}, ${namaRuang(K, pq.r)})`;
    const taruh = (jenis, teks) => { const tk = K.tk(jenis); if (tk) out.push({ jenis, tk, keras: tk === 3, a: a.key, b: b.key, kunci: `${jenis}|${kunci}`, teks }); };
    const sama = a.dosen.filter((d) => b.dosen.includes(d));
    if (sama.length) taruh("dosen", `Dosen ${sama.map((d) => kodeDosen(K, d)).join(", ")} mengajar dua kelas: ${di(a, pa)} dan ${di(b, pb)}.`);
    // mahasiswa: kelas berbeda dari MK & jenis yang sama pasti berisi orang yang berbeda (3A dan 3B Fotogrametri)
    const kembar = a.mk === b.mk && a.jenis === b.jenis && a.kelas !== b.kelas;
    if (a.kohor === b.kohor && !kembar && (!a.kel || !b.kel || iris(a.kel, b.kel))) {
      const beda = a.mk !== b.mk, la = pilihan(a.sifat), lb = pilihan(b.sifat), siapa = namaKelompok(a.kel ? a : b);
      if (beda && ((la && lb) || (a.sifat === "U" && b.sifat === "U"))) taruh("pilihan", `MK pilihan satu angkatan bersamaan: ${di(a, pa)} dan ${di(b, pb)}. Mahasiswa hanya bisa memilih salah satu.`);
      else if (beda && la !== lb) { const [w, pw, l, pl] = la ? [b, pb, a, pa] : [a, pa, b, pb]; taruh("pilihanwajib", `Mahasiswa ${siapa} tidak bisa mengambil MK pilihan ${di(l, pl)} karena bersamaan dengan MK wajib ${di(w, pw)}.`); } else taruh("mahasiswa", `Mahasiswa ${siapa} terbagi: ${di(a, pa)} dan ${di(b, pb)}.`);
    }
    pakai(a, pa).forEach(([ra, sa, la]) => pakai(b, pb).forEach(([rb, sb, lb]) => {
      if (ra !== rb || !(sa < sb + lb && sb < sa + la)) return;
      const r = K.ruang.get(ra);
      if (r && r.bebas) return;
      if (!out.some((o) => o.jenis === "ruang" && o.ruang === ra)) out.push({ jenis: "ruang", tk: 3, keras: true, a: a.key, b: b.key, ruang: ra, kunci: `ruang|${ra}|${kunci}`, teks: `${namaRuang(K, ra)} dipakai dua kelas: ${di(a, pa)} dan ${di(b, pb)}.` });
    }));
    return out;
  }

  /** Apakah masalah m mengenai blok/ujian itu. */
  const kena = (m, k) => m.a === k || m.b === k || (!!m.blok && m.blok.includes(k));
  const menurutPrioritas = (awalan) => (x, y) => y.tk - x.tk || PETA_ATURAN.get(awalan + x.jenis).urut - PETA_ATURAN.get(awalan + y.jenis).urut;
  /** Pisahkan masalah menurut tingkat dan hitung per blok/ujian. Tiap daftar urut dari aturan yang didahulukan. */
  function kelompokkan(semua, izin, awalan = "") {
    const out = { keras: [], lunak: [], imbauan: [], dibolehkan: [] }, per = new Map();
    semua.sort(menurutPrioritas(awalan)).forEach((m) => {
      const jadi = m.keras && izin && izin.has(m.kunci) ? "dibolehkan" : m.keras ? "keras" : m.tk === 2 ? "lunak" : "imbauan";
      out[jadi].push(m);
      new Set(m.blok || [m.a, m.b]).forEach((k) => { if (!k) return; const t = per.get(k) || { keras: 0, lunak: 0, imbauan: 0 }; if (jadi !== "dibolehkan") t[jadi]++; per.set(k, t); });
    });
    return [out, per];
  }

  /** Periksa seluruh simulasi. pos = Map kunci blok → posisi; izin = Set kunci masalah yang dibolehkan. */
  function periksa(K, pos, izin) {
    const perHari = new Map(), semua = [];
    pos.forEach((p, key) => { const b = K.blok.get(key); if (!b) return; semua.push(...sendiri(K, b, p)); if (!perHari.has(p.h)) perHari.set(p.h, []); perHari.get(p.h).push([b, p]); });
    perHari.forEach((xs, h) => {
      const per = new Map();
      for (let i = 0; i < xs.length; i++) { const b = xs[i][0]; b.grup.forEach((g) => catatHarian(per, `G|${g}`, b)); b.dosen.forEach((d) => catatHarian(per, `D|${d}`, b)); for (let j = i + 1; j < xs.length; j++) semua.push(...pasangan(K, b, xs[i][1], xs[j][0], xs[j][1])); }
      semua.push(...lebihSehari(K, per, h));
    });
    K.jalur.forEach((j) => { const m = masalahJalur(K, j, (k) => pos.get(k)); if (m) semua.push(m); });
    const [out, perBlok] = kelompokkan(semua, izin);
    return { ...out, perBlok };
  }

  /** Andaikan blok `key` ditaruh di `p`: daftar masalah yang timbul. abaikan = Set blok yang dianggap tidak ada (mis. lawan tukar). */
  function cekTaruh(K, pos, key, p, { abaikan, izin } = {}) {
    const b = K.blok.get(key), out = sendiri(K, b, p), ada = (k) => (abaikan && abaikan.has(k) ? undefined : pos.get(k)), per = new Map();
    b.grup.forEach((g) => catatHarian(per, `G|${g}`, b)); b.dosen.forEach((d) => catatHarian(per, `D|${d}`, b));
    pos.forEach((q, kk) => {
      if (kk === key || q.h !== p.h || (abaikan && abaikan.has(kk))) return;
      const c = K.blok.get(kk);
      if (!c) return;
      out.push(...pasangan(K, b, p, c, q));
      if (c.kohor === b.kohor) c.grup.forEach((g) => { if (per.has(`G|${g}`)) catatHarian(per, `G|${g}`, c); });
      c.dosen.forEach((d) => { if (per.has(`D|${d}`)) catatHarian(per, `D|${d}`, c); });
    });
    out.push(...lebihSehari(K, per, p.h));
    // jalur yang tertutup karena letak ini (bukan yang memang sudah tertutup oleh blok lain)
    (K.jalurBlok.get(key) || []).forEach((j) => { const m = masalahJalur(K, j, (k) => (k === key ? p : ada(k))); if (m && !masalahJalur(K, j, (k) => (k === key ? undefined : ada(k)))) out.push(m); });
    const [h] = kelompokkan(out, izin);
    return h;
  }

  /* ==================================================================== ujian
     Unit ujian = satu MK (semua kelas teorinya serentak). Posisi ujian = { t: "YYYY-MM-DD", i: sesi 1.., r: [kunci ruang], k: terkunci } */
  function unitUjian(K) {
    const out = new Map();
    K.D.mk.forEach((m) => {
      if (m.ujian === false) return;
      const teori = [...K.kelas.values()].filter((k) => k.mk === m.id && k.jenis === "teori");
      if (!teori.length) return;
      out.set(m.id, { id: m.id, m, kohor: kohorMk(m), kelas: teori, kuota: teori.reduce((n, k) => n + k.kuota, 0), dosen: [...new Set(teori.flatMap((k) => k.dosen))], judul: m.judul_ujian || m.nama });
    });
    return out;
  }

  /** aturan = { sesi: [["07:15","09:15"],…], maks: 2, isi: 100 (% kapasitas ruang yang dipakai saat ujian), mulai, selesai, libur: Set tanggal, sabtu } */
  const hariUtc = (t) => new Date(`${t}T00:00:00Z`).getUTCDay();
  function tanggalBoleh(A, t) {
    const h = hariUtc(t);
    return t >= A.mulai && t <= A.selesai && h !== 0 && (h !== 6 || A.sabtu) && !A.libur.has(t);
  }
  /** Sesi ujian yang memotong waktu salat Jumat (11.30–13.00), selama slot itu memang ditutup di kalender semester. */
  const kenaJumat = (K, A, t, i) => { const s = A.sesi[i - 1]; return !!s && K.tutup.has(506) && hariUtc(t) === 5 && s[0] < "13:00" && s[1] > "11:30"; };
  /** Hubungan dua ujian beda angkatan di sesi yang sama: ["ulang", bawah, atas] | ["lintas", pilihan, wajib] | null. */
  function hubunganUjian(a, b) {
    if (a.m.program !== b.m.program || !a.m.ke || !b.m.ke || a.m.ke === b.m.ke) return null;
    const la = pilihan(a.m.sifat), lb = pilihan(b.m.sifat), [x, y] = a.m.ke < b.m.ke ? [a, b] : [b, a];
    if (!la && !lb) return ["ulang", x, y];
    return la !== lb && x.m.ke >= 5 ? (la ? ["lintas", a, b] : ["lintas", b, a]) : null;
  }
  const teksHubungan = ([jenis, x, y]) => (jenis === "ulang" ? `${namaAngkatan(y.m)} yang mengulang ${x.judul}: ujiannya bersamaan dengan ${y.judul}.` : `${namaAngkatan(y.m)} yang mengambil MK pilihan ${x.judul}: ujiannya bersamaan dengan ${y.judul}.`);

  function periksaUjian(K, unit, pos, A, izin) {
    const semua = [], xs = [...pos.entries()].filter(([id]) => unit.has(id)).map(([id, p]) => [unit.get(id), p]).sort((a, b) => (a[0].id < b[0].id ? -1 : 1));
    const daya = (r) => { const x = K.ruang.get(r); return !x || x.kapasitas == null ? Infinity : Math.floor((x.kapasitas * A.isi) / 100); };
    const taruh = (jenis, a, b, kunci, teks) => { const tk = K.tk(`u_${jenis}`); if (tk) semua.push({ jenis, tk, keras: tk === 3, a, b, kunci: `${jenis}|${kunci}`, teks }); };
    xs.forEach(([u, p]) => {
      if (!tanggalBoleh(A, p.t) || p.i > A.sesi.length) taruh("libur", u.id, null, u.id, `${u.judul}: tanggal atau sesi ini tidak tersedia (libur, akhir pekan, atau di luar masa ujian).`);
      if (kenaJumat(K, A, p.t, p.i)) taruh("jam", u.id, null, u.id, `${u.judul}: sesi ini memotong waktu salat Jumat (11.30–13.00).`);
      if (!p.r.length) taruh("tanparuang", u.id, null, u.id, `${u.judul} belum punya ruang ujian.`);
      else { const d = p.r.reduce((n, r) => n + daya(r), 0); if (d < u.kuota) taruh("kapasitas", u.id, null, u.id, `${u.judul}: ${u.kuota} peserta, daya tampung ruang ${d}.`); }
    });
    for (let i = 0; i < xs.length; i++) for (let j = i + 1; j < xs.length; j++) {
      const [a, p] = xs[i], [b, q] = xs[j];
      if (p.t !== q.t || p.i !== q.i) continue;
      const hub = hubunganUjian(a, b);
      if (a.kohor === b.kohor) taruh("mahasiswa", a.id, b.id, `${a.id}|${b.id}`, `${namaAngkatan(a.m)}: ${a.judul} dan ${b.judul} diujikan bersamaan.`);
      else if (hub) taruh(hub[0], a.id, b.id, `${a.id}|${b.id}`, teksHubungan(hub));
      p.r.filter((r) => q.r.includes(r) && !(K.ruang.get(r) || {}).bebas).forEach((r) => taruh("ruang", a.id, b.id, `${r}|${a.id}|${b.id}`, `${namaRuang(K, r)} dipakai dua ujian bersamaan: ${a.judul} dan ${b.judul}.`));
      const sama = a.dosen.filter((d) => b.dosen.includes(d));
      if (sama.length) taruh("dosen", a.id, b.id, `${a.id}|${b.id}`, `Dosen ${sama.map((d) => kodeDosen(K, d)).join(", ")} punya dua ujian bersamaan: ${a.judul} dan ${b.judul}.`);
    }
    const harian = new Map();
    xs.forEach(([u, p]) => { const k = `${u.kohor}|${p.t}`; if (!harian.has(k)) harian.set(k, []); harian.get(k).push(u); });
    harian.forEach((us, k) => { if (us.length > A.maks) us.forEach((u) => taruh("padat", u.id, null, `${u.id}|${k}`, `${namaAngkatan(u.m)} ujian ${us.length} kali pada hari yang sama (batas ${A.maks}).`)); });
    const [out, perUnit] = kelompokkan(semua, izin, "u_");
    return { ...out, perUnit };
  }
  /** Andaikan ujian `id` ditaruh di `p`: masalah yang mengenai ujian itu. Hanya tanggal yang sama yang berpengaruh. */
  function cekUjian(K, unit, pos, A, id, p, izin) {
    const coba = new Map([...pos].filter(([k, q]) => k !== id && q.t === p.t)); coba.set(id, p);
    const h = periksaUjian(K, unit, coba, A, izin), milik = (m) => kena(m, id);
    return { keras: h.keras.filter(milik), lunak: h.lunak.filter(milik), imbauan: h.imbauan.filter(milik), dibolehkan: h.dibolehkan.filter(milik) };
  }
  function namaAngkatan(m) {
    if (m.program === "S1") return `Semester ${m.ke || "?"}`;
    if (m.program === "IUP") return `IUP semester ${m.ke || "?"}`;
    return (m.program === "MBR" ? "S2 MBR" : m.program) + (m.ke ? ` semester ${m.ke}` : "");
  }

  /* ==================================================================== rencana impor
     Baris usulan impor satu program dari katalog SIPORTO (RPC jd_katalog). Sumber pilihan awal, menurut urutan:
       1. Pembagian Beban Mengajar (SIPINTAS) semester itu: MK, jumlah kelas, dosen;   2. penawaran SIPORTO semester itu;
       3. MK wajib kurikulum terbaru yang semesternya sesuai ganjil/genap.
     IUP dan S2 MBR hanya dipilihkan dari sumber 1: SIPORTO tidak mencatat MK mana yang dibuka untuk keduanya. */
  const TANPA_KELAS = /\b(skripsi|tesis|disertasi|tugas akhir|kerja praktik|kuliah kerja nyata|kkn|kemah kerja|proyek rekayasa|magang|publikasi|penelitian [12]|ujian (proposal|komprehensif|kualifikasi))\b/i;
  const PROGRAM = ["S1", "IUP", "S2", "MBR", "S3"];
  const jenjangProgram = (p) => (p === "IUP" ? "S1" : p === "MBR" ? "S2" : p);
  const kunciBawaan = (program, sifat) => (program === "S1" ? (pilihan(sifat) || sifat === "U" ? "S1P" : "S1W") : program);
  /** Label kelas bawaan: A, B, C … ; IUP satu kelas = "IUP", lebih = IUP1, IUP2. */
  const labelBawaan = (program, n) => Array.from({ length: n }, (_, i) => (program === "IUP" ? (n === 1 ? "IUP" : `IUP${i + 1}`) : String.fromCharCode(65 + i)));

  function rencanaImpor(katalog, semester, program, { pakaiBm = true } = {}) {
    const atur = lengkapiAturan(semester.aturan), genap = semester.kode.endsWith("-2"), jenjang = jenjangProgram(program), semua = katalog.mk.filter((m) => m.jenjang === jenjang);
    const terbaru = Math.max(...semua.map((m) => m.tahun)), bm = pakaiBm ? katalog.bm : {};
    const adaBm = Object.keys(bm).some((k) => k.startsWith(`${program}|`)), manual = program === "IUP" || program === "MBR", adaTawar = !manual && semua.some((m) => m.tawar);
    return semua.map((m) => {
      const b = bm[`${program}|${m.id}`], tanpaKelas = TANPA_KELAS.test(m.nama) || m.ta;
      const ke = (b && b.ke) || m.ke || null, sifat = m.sifat || (b && b.sifat) || (jenjang === "S1" ? "W" : "PW");
      const [jumlah, kuota] = semester.bawaan[kunciBawaan(program, sifat)];
      const teori = (m.sks || 0) - m.praktikum, sesuai = ke ? (ke % 2 === 0) === genap : null;
      const sumber = b ? "bm" : adaTawar && m.tawar ? "siporto" : "bawaan";
      const dasar = b ? b.kelas.flatMap((k) => (k.n > 1 ? labelBawaan(program, k.n) : [k.label]).map((label) => ({ label, dosen: k.dosen, luar: k.luar })))
        : labelBawaan(program, jumlah).map((label) => ({ label, dosen: m.pengampu, luar: null }));
      const bracket = cariBracket(atur, { program, nama: m.nama });            // MK bersama FT: satu pertemuan utuh dalam sesinya, tidak dipecah 2 + 1
      const kelas = [teori > 0 && "teori", m.praktikum > 0 && "praktikum"].filter(Boolean).flatMap((jenis) => dasar.map((k) => ({ jenis, label: k.label, kuota, dosen: k.dosen, luar: k.luar, ...(bracket && jenis === "teori" && teori <= 3 ? { pola: [teori] } : {}) })));
      return { program, mk_id: m.id, kode: m.kode, nama: m.nama, sks: m.sks, tahun: m.tahun, kurikulum: m.kurikulum, ke, sifat, teori, praktikum: m.praktikum, kelas, bracket, sumber, sesuai, tanpaKelas, terbaru: m.tahun === terbaru,
        sksBm: b && b.sks && Number(b.sks) !== m.sks ? Number(b.sks) : null, ada: m.ada.includes(program),
        pilih: !m.ada.includes(program) && !tanpaKelas && !!m.sks && (adaBm ? !!b : manual ? false : adaTawar ? m.tawar : m.tahun === terbaru && sifat === "W" && sesuai === true) };
    }).sort((x, y) => (x.ke || 99) - (y.ke || 99) || y.tahun - x.tahun || (x.kode < y.kode ? -1 : 1));
  }

  return { ATURAN, PETA_ATURAN, lengkapiAturan, cariBracket, teksBracket, teksProgram, daftar, daftarJalur, dalamBracket, waktuBlok, jamBlok, kena, cekUjian, kenaJumat, keLapangan,
    PROGRAM, jenjangProgram, kunciBawaan, labelBawaan, rencanaImpor, HARI, JEDA_SIANG, siapkan, periksa, cekTaruh, sendiri, pasangan, unitUjian, periksaUjian, tanggalBoleh, rentangJam, namaRuang, kodeDosen, namaKelompok, namaAngkatan, pilihan, kohorMk };
});
