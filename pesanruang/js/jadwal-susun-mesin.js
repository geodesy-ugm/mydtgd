/* ============================================================
   Susun otomatis — mesin penyusun Simulasi Jadwal (MyDTGD 2.0)
   Berjalan di Web Worker (dipanggil jadwal-susun.js) supaya halaman tetap bisa dipakai selama menghitung.
   Tidak punya aturan sendiri: semua penilaian lewat JadwalAturan, jadi tingkat dan urutan di "Aturan jadwal" langsung berlaku.
   Cara kerja: letakkan mulai dari yang pilihannya paling sedikit, lalu pindahkan satu per satu yang masih bermasalah
   (simulated annealing) sampai tidak membaik lagi. Yang tidak bisa diletakkan tanpa melanggar aturan wajib tetap
   di daftar "Belum dijadwalkan". Kotak yang terkunci tidak pernah dipindah.
   ============================================================ */
if (typeof WorkerGlobalScope !== "undefined" && self instanceof WorkerGlobalScope) importScripts(`jadwal-aturan.js${self.location.search}`);
(function (root, pabrik) {
  if (typeof module === "object" && module.exports) module.exports = pabrik(require("./jadwal-aturan.js"));
  else root.JadwalSusun = pabrik(root.JadwalAturan);
})(typeof self !== "undefined" ? self : this, function (A) {
  "use strict";
  const DASAR = { 3: 300, 2: 12, 1: 3.5 }, JUMLAH = A.ATURAN.length;
  /** Biaya satu pelanggaran: menurut tingkatnya, lalu sedikit lebih besar untuk aturan yang urutannya lebih atas. */
  const bobot = (xs, awalan) => xs.reduce((n, m) => n + DASAR[m.tk] * (1.4 - (0.4 * A.PETA_ATURAN.get(awalan + m.jenis).urut) / JUMLAH), 0);
  const acak = (benih) => { let s = benih >>> 0; return () => { s = (s + 0x6d2b79f5) | 0; let t = Math.imul(s ^ (s >>> 15), 1 | s); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; };

  const derau = (rnd) => -Math.log(-Math.log(rnd() || 1e-9));                                            // Gumbel: yang terkecil dari (biaya - suhu x derau) = terpilih acak dengan peluang sebanding exp(-biaya/suhu)

  /** Mesin umum (simulated annealing). S = { pos, bebas, opsi: Map k → [letak], cari(k, suhu, rnd) → [letak, biaya], biaya(k, p), keras(k, p), pasang(k, p), lepas(k), hitung(), rapikan() }.
      biaya(k, p) = tambahan biaya bila k (sedang tidak di papan) diletakkan di p, jadi jumlahnya selalu tepat.
      Satu putaran: suhu turun dari 1,2 ke 0,1 (selera bernilai di bawah 2, aturan 3,5 ke atas). Selesai bila semua aturan terpenuhi di akhir putaran, atau beberapa putaran tidak lagi membaik. */
  function mesin(S, { benih = Date.now(), batas = 60000, langkahPerKotak = 900, lamaPutaran = 12000, putaranSabar = 2, bahan = false } = {}) {
    if (bahan) return S;                                                                                 // hanya untuk uji: biaya cepat dibandingkan dengan JadwalAturan
    const rnd = acak(benih), { pos, bebas, opsi } = S, bisa = bebas.filter((k) => opsi.get(k).length), PUTAR = Math.max(1500, langkahPerKotak * bisa.length);
    const awal = bisa.map((k) => [k, opsi.get(k).length + rnd()]).sort((a, b) => b[1] - a[1]).map((x) => x[0]);   // diambil dari belakang: pilihan tersedikit lebih dulu
    const isi = bisa.map((k) => (S.banyak ? S.banyak(k) : opsi.get(k).length)), kemungkinan = { log: isi.reduce((n, x) => n + Math.log10(x), 0), kotak: bisa.length, rata: bisa.length ? isi.reduce((n, x) => n + x, 0) / bisa.length : 0 };   // hanya dihitung, tidak dijelajahi satu per satu
    let ditimbang = 0, total = 0, nilai = Infinity, terbaik = [], baru = false, hasil = null, pakai = 0, mulai = 0, langkah = 0, membaik = 0, putaran = 0, antre = [], usai = !bisa.length, berhenti = false;
    const catat = () => { if (total >= nilai - 1e-6) return; if (nilai - total > 0.5) membaik = putaran; nilai = total; terbaik = bisa.map((k) => [k, pos.get(k)]); baru = true; };
    const kembali = () => { bisa.forEach((k) => S.lepas(k)); terbaik.forEach(([k, p]) => S.pasang(k, p)); total = nilai; };
    function satu(t) {
      if (awal.length) { const k = awal.pop(), [p, c] = S.cari(k, 0.05, rnd); ditimbang += opsi.get(k).length; S.pasang(k, p); total += c; if (!awal.length) { mulai = t; catat(); } return; }
      const maju = Math.max(langkah / PUTAR, (t - mulai) / lamaPutaran);
      if (maju >= 1) { kembali(); putaran++; mulai = t; langkah = 0; const s = keadaan(); if (!(s.keras + s.lunak + s.imbauan) || putaran - membaik > putaranSabar) berhenti = true; return; }
      if (!antre.length) antre = bisa.map((k) => [k, rnd()]).sort((a, b) => a[1] - b[1]).map((x) => x[0]);
      const k = antre.pop(), lama = pos.get(k), suhu = 1.2 * (0.1 / 1.2) ** maju; S.lepas(k);
      const cl = S.biaya(k, lama); if (cl < suhu && rnd() < 0.5) { S.pasang(k, lama); return; }             // sudah baik: separuhnya dilewati
      langkah++; ditimbang += opsi.get(k).length; const [p, c] = S.cari(k, suhu, rnd); S.pasang(k, p); total += c - cl; catat();
    }
    function keadaan() {
      if (baru) { const kini = bisa.map((k) => [k, pos.get(k)]), t = total; kembali(); hasil = S.hitung(); bisa.forEach((k) => S.lepas(k)); kini.forEach(([k, p]) => S.pasang(k, p)); total = t; baru = false; }
      return { ...hasil, maju: Math.min(1, (putaran + Math.max(langkah / PUTAR, (pakai - mulai) / lamaPutaran)) / (putaranSabar + 1)) };
    }
    return {
      /** Banyaknya susunan yang mungkin (10^log): hasil kali pilihan letak tiap kotak yang memenuhi aturan wajibnya sendiri, sebelum bentrok antarkotak diperiksa. */
      kemungkinan, get ditimbang() { return ditimbang; },
      /** Bekerja selama ms, lalu kembali supaya pesan lain bisa diterima. */
      langkah(ms) {
        const t0 = Date.now(); let t = t0;
        while (!usai && !berhenti && t - t0 < ms) { for (let i = 0; i < 8 && !berhenti; i++) satu(pakai + t - t0); t = Date.now(); }
        pakai += t - t0; usai = usai || berhenti || pakai >= batas;
        return awal.length ? { usai, maju: 0 } : { ...keadaan(), usai };
      },
      berhenti() { berhenti = true; },
      tuntas() {
        while (awal.length) satu(pakai);
        if (bisa.length) kembali();
        const keluar = [];                                                                              // masih melanggar aturan wajib: keluarkan, lalu coba sekali lagi di tempat yang bersih
        for (;;) { let x = null, n = 0; bisa.forEach((k) => { const p = pos.get(k), c = p ? S.keras(k, p) : 0; if (c > n) { n = c; x = k; } }); if (!x) break; S.lepas(x); keluar.push(x); }
        keluar.reverse().forEach((k) => { let b = null, n = Infinity; opsi.get(k).forEach((o) => { const c = S.biaya(k, o); if (c < n && !S.keras(k, o)) { n = c; b = o; } }); if (b) S.pasang(k, b); });
        if (S.rapikan) S.rapikan();
        return { letak: bebas.filter((k) => pos.has(k)).map((k) => [k, pos.get(k)]), sisa: bebas.filter((k) => !pos.has(k)) };
      },
    };
  }

  /* ------------------------------------------------------------------ papan kuliah
     awal = Map blok → letak yang sudah ada. ulang: semua yang tidak terkunci disusun lagi; kalau tidak, yang sudah di papan tetap. */
  function kuliah(K, awal, { ulang = false, izin = null, ...lain } = {}) {
    const pos = new Map(), bebas = [], saudara = new Map(), { maks, maks_dosen: maksD, jeda } = K.atur.istirahat, boleh = (m) => !(m.keras && izin && izin.has(m.kunci));
    const wajib = (b) => !A.pilihan(b.sifat) && !!b.m.ke;
    K.blok.forEach((b, k) => saudara.set(b.kelas, [...(saudara.get(b.kelas) || []), k]));

    /* ---- tabel cepat. Isinya ditanyakan ke JadwalAturan sekali di awal (bukan aturan tulisan sendiri), lalu dipakai ratusan ribu kali. */
    const ks = [...K.blok.keys()], no = new Map(ks.map((k, i) => [k, i])), B = ks.map((k) => K.blok.get(k)), N = ks.length, L = B.map((b) => b.lama), HARI_KE = new Int8Array(N), SLOT_KE = new Int8Array(N);   // HARI_KE 0 = tidak di papan
    const TUMPUK = new Float64Array(N * N), SAMBUNG = new Float64Array(N * N), di = (h, s) => ({ h, s, r: null, a: null });
    for (let i = 0; i < N; i++) for (let j = i + 1; j < N; j++) {
      TUMPUK[i * N + j] = TUMPUK[j * N + i] = bobot(A.pasangan(K, B[i], di(6, 1), B[j], di(6, 1)).filter(boleh), "");                         // bila bersamaan
      SAMBUNG[i * N + j] = SAMBUNG[j * N + i] = bobot(A.pasangan(K, B[i], di(6, 9 - Math.min(8, L[i])), B[j], di(6, 9)).filter(boleh), "");      // bila bersambung tanpa jeda
    }
    const menit = (t) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5));
    const JAM = B.map((b) => Array.from({ length: 7 * 13 }, (_, x) => { const h = Math.floor(x / 13), s = x % 13; return h && s ? A.waktuBlok(K, b, { h, s }).map(menit) : null; }));
    function biayaPasangan(i, h, s) {
      let n = 0; const e = s + L[i], a = i * N;
      for (let j = 0; j < N; j++) {
        if (HARI_KE[j] !== h || j === i) continue;
        const t = SLOT_KE[j];
        if (t < e && s < t + L[j]) n += TUMPUK[a + j];
        else if (SAMBUNG[a + j] && (t >= e ? JAM[j][h * 13 + t][0] - JAM[i][h * 13 + s][1] : JAM[i][h * 13 + s][0] - JAM[j][h * 13 + t][1]) < jeda) n += SAMBUNG[a + j];
      }
      return n;
    }
    // MK yang tertutup untuk semester lain (mengulang, lintas semester): tertutup bila semua kelasnya bersamaan dengan kuliah wajib kelompok itu
    const jalur = new Map(), jalurKe = (j) => { if (!jalur.has(j)) jalur.set(j, { kelas: j.kelas.map((c) => c.blok.map((k) => no.get(k))), lawan: j.lawan.map((k) => no.get(k)), n: bobot([{ jenis: j.aturan, tk: K.tk(j.aturan) }], "") }); return jalur.get(j); };
    const JALUR = ks.map((k) => (K.jalurBlok.get(k) || []).filter((j) => K.tk(j.aturan) && boleh({ keras: K.tk(j.aturan) === 3, kunci: j.id })).map(jalurKe));
    function tertutup(j) {
      for (const c of j.kelas) {
        let kena = false;
        for (const x of c) { const h = HARI_KE[x]; if (!h) continue; const s = SLOT_KE[x], e = s + L[x]; for (const y of j.lawan) if (HARI_KE[y] === h && SLOT_KE[y] < e && s < SLOT_KE[y] + L[y]) { kena = true; break; } if (kena) break; }
        if (!kena) return false;
      }
      return true;
    }
    function biayaJalur(i, h, s) {
      let n = 0; HARI_KE[i] = h; SLOT_KE[i] = s;
      for (const j of JALUR[i]) if (tertutup(j)) { HARI_KE[i] = 0; if (!tertutup(j)) n += j.n; HARI_KE[i] = h; }
      HARI_KE[i] = 0; return n;
    }
    // batas kelas per hari: biayanya per kelebihan, jadi kelas keempat dan kelima sama-sama terhitung
    const satu = (jenis) => { const tk = K.tk(jenis); return tk ? bobot([{ jenis, tk }], "") : 0; }, bMhs = satu("maksmhs"), bDosen = satu("maksdosen"), tabel = new Map();
    const catatan = (g) => { if (!tabel.has(g)) tabel.set(g, { kelas: Array.from({ length: 7 }, () => new Map()), wajib: new Int16Array(7), batas: g[0] === "G" ? maks : maksD, n: g[0] === "G" ? bMhs : bDosen }); return tabel.get(g); };
    const KELOMPOK = B.map((b) => [...b.grup.map((g) => catatan(`G|${g}`)), ...b.dosen.map((d) => catatan(`D|${d}`))]), ANGKATAN = B.map((b) => (wajib(b) ? b.grup.map((g) => catatan(`G|${g}`)) : []));
    const penuh = (n) => Math.max(0, n - 8) * 0.2;
    function biayaHarian(i, h) { let n = 0; for (const g of KELOMPOK[i]) if (g.n) { const m = g.kelas[h]; if (m.size >= g.batas && !m.has(B[i].kelas)) n += g.n; } for (const g of ANGKATAN[i]) n += penuh(g.wajib[h] + L[i]) - penuh(g.wajib[h]); return n; }
    const terisi = new Map(), isiRuang = (r, h) => { const x = `${r}|${h}`; if (!terisi.has(x)) terisi.set(x, new Int16Array(20)); return terisi.get(x); };
    function ubah(k, p, n) {
      const i = no.get(k), b = B[i], h = p.h; HARI_KE[i] = n > 0 ? h : 0; SLOT_KE[i] = p.s;
      for (const g of KELOMPOK[i]) { const m = g.kelas[h], y = (m.get(b.kelas) || 0) + n; if (y) m.set(b.kelas, y); else m.delete(b.kelas); }
      for (const g of ANGKATAN[i]) g.wajib[h] += n * b.lama;
      const pakai = (r, lama) => { const t = isiRuang(r, h); for (let s = p.s; s < p.s + lama; s++) t[s] += n; };
      if (p.r) pakai(p.r, b.lama); if (p.a && `D:${p.a}` !== p.r) pakai(`D:${p.a}`, 1);
    }
    const pasang = (k, p) => { pos.set(k, p); ubah(k, p, 1); }, lepas = (k) => { const p = pos.get(k); if (p) { ubah(k, p, -1); pos.delete(k); } };
    K.blok.forEach((b, k) => { const p = awal.get(k); if (p && (p.k || !ulang)) pasang(k, p); else bebas.push(k); });
    const ada = [...K.ruang.values()].filter((r) => r.aktif), kelas = ada.filter((r) => r.kelompok === "kuliah"), lab = ada.filter((r) => r.kelompok === "lab"), lapangan = ada.filter((r) => r.gedung === "Luar ruang"), sglc = ada.filter((r) => r.luar && r.gedung !== "Luar ruang");
    const diLuar = (b) => A.keLapangan(b) && lapangan.length > 0, briefing = kelas.filter((r) => r.briefing).map((r) => r.kode);
    const ruangUntuk = (b) => (diLuar(b) ? lapangan : b.jenis === "praktikum" ? lab : !b.m.sglc || !sglc.length ? kelas : K.tk("sglc") ? sglc : [...sglc, ...kelas]);
    const utama = new Map([...K.blok.values()].map((b) => [b.key, b.jenis === "teori" && kelas.some((r) => r.prioritas && r.prioritas.includes(b.m.program) && r.kapasitas >= b.kuota)]));
    function susunOpsi(k) {
      const b = K.blok.get(k), rs = [...ruangUntuk(b).map((r) => r.kunci), null], out = [], hari = K.D.semester.sabtu ? 6 : 5;
      for (let h = 1; h <= hari; h++) for (let s = 1; s + b.lama <= 13; s++) {
        if (A.sendiri(K, b, { h, s, r: null }).some((m) => m.keras && m.jenis !== "tanparuang")) continue;
        rs.forEach((r) => (r && diLuar(b) ? [...briefing, null] : [null]).forEach((a) => { const p = { h, s, r, a, k: false }; if (!A.sendiri(K, b, p).some((m) => m.keras)) out.push(p); }));   // praktikum lapangan: briefing di jam pertama
      }
      return out;
    }
    const RUANG = bobot([{ jenis: "ruang", tk: 3 }], "") / 2, JENIS_WAKTU = new Set(["jam", "bracket", "jambracket", "jamkosong"]);
    /* Biaya satu letak = bagian waktu (sama untuk semua ruang di jam itu) + bagian ruang. Di dalamnya ada selera yang selalu kalah oleh aturan:
       pertemuan sekelas di hari lain, sesi sore terakhir, ruang pas ukurannya, hari mahasiswa tidak terlalu penuh. */
    const tetapWaktu = (b, p) => { const akhir = p.s + b.lama - 1; return bobot(A.sendiri(K, b, { ...p, r: null, a: null }).filter((m) => JENIS_WAKTU.has(m.jenis) && boleh(m)), "") + (akhir >= 11 ? 0.25 : akhir >= 10 ? 0.15 : 0); };
    function biayaWaktu(i, h, s) {
      let n = biayaPasangan(i, h, s) + biayaJalur(i, h, s) + biayaHarian(i, h);
      for (const x of saudara.get(B[i].kelas)) { const q = x !== ks[i] && pos.get(x); if (q && q.h === h) n += q.s + K.blok.get(x).lama === s || s + L[i] === q.s ? 1.5 : 1.9; }   // bila terpaksa sehari, sebaiknya bersambung (3 SKS sekaligus)
      return n;
    }
    const tetapRuang = (b, p) => {
      const r = p.r ? K.ruang.get(p.r) : null, n = bobot(A.sendiri(K, b, p).filter((m) => !JENIS_WAKTU.has(m.jenis) && boleh(m)), ""); if (!r) return n;
      return n + (r.bebas && !diLuar(b) ? 0.2 : 0) + (diLuar(b) && briefing.length && !p.a ? 1 : 0) + (r.kapasitas ? 0.15 * Math.max(0, 1 - b.kuota / r.kapasitas) : 0) + (utama.get(b.key) && !(r.prioritas && r.prioritas.includes(b.m.program)) ? 0.25 : 0);
    };
    const terpakai = (p) => (p.r && !K.ruang.get(p.r).bebas ? isiRuang(p.r, p.h) : null);
    function biayaRuang(i, p, t) {
      let n = p.a && `D:${p.a}` !== p.r ? isiRuang(`D:${p.a}`, p.h)[p.s] * RUANG * 2 : 0; if (t) for (let s = p.s; s < p.s + L[i]; s++) n += t[s] * RUANG;
      for (const x of saudara.get(B[i].kelas)) { const q = x !== ks[i] && pos.get(x); if (q && q.r !== p.r) n += 0.1; }
      return n;
    }
    const opsi = new Map(), jamnya = new Map();
    bebas.forEach((k) => { const b = K.blok.get(k), os = susunOpsi(k), g = new Map(); opsi.set(k, os); os.forEach((p) => { const x = p.h * 100 + p.s; if (!g.has(x)) g.set(x, [p.h, p.s, tetapWaktu(b, p), []]); g.get(x)[3].push([p, tetapRuang(b, p), terpakai(p)]); }); jamnya.set(k, [...g.values()]); });
    return mesin({ pos, bebas, opsi, banyak: (k) => opsi.get(k).filter((p) => p.r).length || opsi.get(k).length, pasang, lepas, keras: (k, p) => A.cekTaruh(K, pos, k, p, { izin }).keras.length,
      biaya: (k, p) => { const i = no.get(k), b = B[i]; return tetapWaktu(b, p) + biayaWaktu(i, p.h, p.s) + tetapRuang(b, p) + biayaRuang(i, p, terpakai(p)); },
      cari(k, suhu, rnd) {
        const i = no.get(k), ruah = suhu * 9; let pilih = null, c = Infinity, n = Infinity;              // ruah: letak yang semahal ini praktis tidak mungkin terpilih
        for (const [h, s, t0, xs] of jamnya.get(k)) { if (t0 - ruah > n) continue; const w = t0 + biayaWaktu(i, h, s); if (w - ruah > n) continue; for (const [p, t, isi] of xs) { const x = w + t + biayaRuang(i, p, isi), y = x - suhu * derau(rnd); if (y < n) { n = y; c = x; pilih = p; } } }
        return [pilih, c];
      },
      hitung: () => { const h = A.periksa(K, pos, izin); return { keras: h.keras.length, lunak: h.lunak.length, imbauan: h.imbauan.length }; } }, lain);
  }

  /* ------------------------------------------------------------------ papan UTS/UAS
     at = aturan ujian (J.aturanUjian); letakKuliah = Map blok → letak kuliah, supaya ujian sebisanya di ruang kuliahnya. */
  const SOAL_RUANG = new Set(["ruang", "kapasitas", "tanparuang"]);
  function ujian(K, awal, at, { ulang = false, izin = null, letakKuliah = new Map(), ...lain } = {}) {
    const unit = A.unitUjian(K), pos = new Map(), bebas = [], sel = [];
    unit.forEach((u, k) => { const p = awal.get(k); if (p && (p.k || !ulang)) pos.set(k, p); else bebas.push(k); });
    for (let t = Date.parse(`${at.mulai}T00:00:00Z`); t <= Date.parse(`${at.selesai}T00:00:00Z`); t += 864e5) { const d = new Date(t).toISOString().slice(0, 10); if (A.tanggalBoleh(at, d)) at.sesi.forEach((_, i) => sel.push({ t: d, i: i + 1, r: [], k: false })); }
    const daya = (r) => { const x = K.ruang.get(r); return !x || x.kapasitas == null ? Infinity : Math.floor((x.kapasitas * at.isi) / 100); }, bersama = (r) => !!(K.ruang.get(r) || {}).bebas;
    const dep = [...K.ruang.values()].filter((r) => r.kelompok === "kuliah" && r.aktif).map((r) => r.kunci).sort((a, b) => daya(a) - daya(b)), KURSI = dep.reduce((n, r) => n + daya(r), 0) * 0.85;
    const ruangKuliah = new Map([...unit].map(([k, u]) => { const rs = [...new Set(u.kelas.map((c) => c.pola.map((_, n) => (letakKuliah.get(`${c.id}:${n + 1}`) || {}).r).find(Boolean)))]; return [k, rs.every(Boolean) ? rs : null]; }));
    const kursi = (k) => (ruangKuliah.get(k) && ruangKuliah.get(k).every(bersama) ? 0 : unit.get(k).kuota), cukup = (rs, u) => rs.reduce((n, r) => n + daya(r), 0) >= u.kuota;
    const cek = (k, p) => { const c = A.cekUjian(K, unit, pos, at, k, { ...p, r: [] }, izin); ["keras", "lunak", "imbauan"].forEach((x) => { c[x] = c[x].filter((m) => !SOAL_RUANG.has(m.jenis)); }); return c; };
    /* tabel cepat seperti papan kuliah: hubungan tiap dua ujian ditanyakan sekali ke JadwalAturan */
    const ks = [...unit.keys()], no = new Map(ks.map((k, i) => [k, i])), N = ks.length, U = ks.map((k) => unit.get(k)), KURSI_U = ks.map(kursi), SEL = new Map(sel.map((s, i) => [`${s.t}|${s.i}`, i])), DI = new Int16Array(N).fill(-1);
    const TUMPUK = new Float64Array(N * N), contoh = sel[0], satu = (jenis) => { const tk = K.tk(jenis); return tk ? bobot([{ jenis: jenis.slice(2), tk }], "u_") : 0; }, bPadat = satu("u_padat");
    if (contoh) for (let i = 0; i < N; i++) for (let j = i + 1; j < N; j++) {
      const h = A.periksaUjian(K, unit, new Map([[ks[i], contoh], [ks[j], contoh]]), { ...at, maks: 9 }, izin);
      TUMPUK[i * N + j] = TUMPUK[j * N + i] = bobot([...h.keras, ...h.lunak, ...h.imbauan].filter((m) => m.a && m.b && !SOAL_RUANG.has(m.jenis)), "u_");
    }
    const padat = (n) => (n > at.maks ? n * bPadat : 0);
    function biaya(k, p) {
      const i = no.get(k), s = SEL.get(`${p.t}|${p.i}`); let n = 0, isi = KURSI_U[i], sehari = 0;
      for (let j = 0; j < N; j++) {
        const q = DI[j]; if (q < 0 || j === i || sel[q].t !== p.t) continue;
        if (q === s) { n += TUMPUK[i * N + j]; isi += KURSI_U[j]; }
        if (U[j].kohor === U[i].kohor) { sehari++; n += Math.abs(sel[q].i - p.i) === 1 ? 0.35 : 0.25; }      // seangkatan sebisanya di hari berbeda, atau tidak berurutan
      }
      return n + padat(sehari + 1) - padat(sehari) + Math.max(0, isi - KURSI) / 4;
    }
    const pasang = (k, p) => { pos.set(k, p); const s = SEL.get(`${p.t}|${p.i}`); DI[no.get(k)] = s === undefined ? -1 : s; }, lepas = (k) => { pos.delete(k); DI[no.get(k)] = -1; };
    [...pos].forEach(([k, p]) => pasang(k, p));
    function bagi(ids, terpakai, diKuliah) {
      const pakai = new Set(terpakai), out = new Map(); let gagal = 0;
      [...ids].sort((a, b) => unit.get(b).kuota - unit.get(a).kuota).forEach((k) => {
        const u = unit.get(k), rk = ruangKuliah.get(k), kosong = (r) => bersama(r) || !pakai.has(r); let rs = rk && (diKuliah || rk.every(bersama)) && rk.every(kosong) && cukup(rk, u) ? rk : null;
        if (!rs) { const a = []; [...u.kelas].sort((x, y) => y.kuota - x.kuota).forEach((c) => { const r = dep.find((x) => kosong(x) && !a.includes(x) && daya(x) >= c.kuota); if (r) a.push(r); }); if (a.length === u.kelas.length) rs = a; }
        if (!rs) { const a = []; for (const r of dep.slice().reverse()) if (kosong(r)) { a.push(r); if (cukup(a, u)) { rs = a; break; } } }
        if (rs) rs.forEach((r) => pakai.add(r)); else gagal++;
        out.set(k, rs || []);
      });
      return [out, gagal];
    }
    /** Ruang dipilihkan setelah harinya tersusun: ruang kuliahnya bila bisa, kalau tidak ruang terkecil yang cukup. Yang tidak kebagian dicoba di sesi lain. */
    function rapikan() {
      const isiSel = (s) => { const ids = [], lama = []; pos.forEach((p, k) => { if (p.t === s.t && p.i === s.i) (bebas.includes(k) ? ids : lama).push(k); }); return [ids, lama.flatMap((k) => pos.get(k).r)]; };
      const coba = (s, tambah) => { const [ids, pakai] = isiSel(s), xs = tambah ? [...ids, tambah] : ids, a = bagi(xs, pakai, true); return a[1] ? [a, bagi(xs, pakai, false)].sort((x, y) => x[1] - y[1])[0] : a; };
      const pasangRuang = (m, s) => m.forEach((r, k) => pasang(k, { ...s, r }));
      sel.forEach((s) => pasangRuang(coba(s)[0], s));
      bebas.filter((k) => pos.has(k) && !pos.get(k).r.length).forEach((k) => {
        const lama = pos.get(k); lepas(k); const batas = biaya(k, lama) + 0.6;
        const s = sel.filter((x) => !cek(k, x).keras.length).map((x) => [x, biaya(k, x)]).sort((a, b) => a[1] - b[1]).find(([x, c]) => c <= batas && !coba(x, k)[1]);
        if (s) pasangRuang(coba(s[0], k)[0], s[0]); else pasang(k, lama);
      });
    }
    const kosong = new Map(), opsi = new Map(bebas.map((k) => [k, sel.filter((p) => !A.cekUjian(K, unit, kosong, at, k, p, izin).keras.some((m) => !SOAL_RUANG.has(m.jenis)))]));
    return mesin({ pos, bebas, opsi, rapikan, biaya, pasang, lepas, keras: (k, p) => cek(k, p).keras.length,
      cari(k, suhu, rnd) { let b = null, c = Infinity, n = Infinity; opsi.get(k).forEach((o) => { const x = biaya(k, o), y = x - suhu * derau(rnd); if (y < n) { n = y; c = x; b = o; } }); return [b, c]; },
      hitung: () => { const h = A.periksaUjian(K, unit, pos, at, izin), n = (x) => h[x].filter((m) => !SOAL_RUANG.has(m.jenis)).length; return { keras: n("keras"), lunak: n("lunak"), imbauan: n("imbauan") }; } }, lain);
  }
  return { kuliah, ujian };
});

/* Percakapan dengan halaman: {jenis, D, awal, izin, ulang, aturan, letakKuliah} → {tipe:"mulai", kemungkinan}, {tipe:"maju"|"selesai", ditimbang}; "berhenti" = pakai yang terbaik sejauh ini. */
if (typeof WorkerGlobalScope !== "undefined" && self instanceof WorkerGlobalScope) {
  let m = null;
  self.onmessage = ({ data }) => {
    if (data === "berhenti") { if (m) m.berhenti(); return; }
    const K = self.JadwalAturan.siapkan(data.D), o = { ulang: data.ulang, izin: data.izin, letakKuliah: data.letakKuliah };
    m = data.jenis === "kuliah" ? self.JadwalSusun.kuliah(K, data.awal, o) : self.JadwalSusun.ujian(K, data.awal, data.aturan, o);
    const putar = () => { const s = m.langkah(200); self.postMessage(s.usai ? { tipe: "selesai", ...m.tuntas(), ditimbang: m.ditimbang } : { tipe: "maju", ...s, ditimbang: m.ditimbang }); if (!s.usai) setTimeout(putar, 0); };
    self.postMessage({ tipe: "mulai", kemungkinan: m.kemungkinan }); putar();
  };
}
