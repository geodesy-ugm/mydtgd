/* ============================================================
   Susun otomatis — mesin penyusun Simulasi Jadwal (MyDTGD 2.0)
   Berjalan di Web Worker (dipanggil jadwal-susun.js) supaya halaman tetap bisa dipakai selama menghitung.
   Tidak punya aturan sendiri: semua penilaian lewat JadwalAturan, jadi tingkat dan urutan di "Aturan jadwal" langsung berlaku.
   Cara kerja: letakkan mulai dari yang pilihannya paling sedikit, lalu pindahkan satu per satu yang masih bermasalah
   (simulated annealing) sampai tidak membaik lagi. Yang tidak bisa diletakkan tanpa melanggar aturan wajib tetap
   di daftar "Belum dijadwalkan". Kotak yang terkunci tidak pernah dipindah.
   ============================================================ */
if (typeof WorkerGlobalScope !== "undefined" && self instanceof WorkerGlobalScope) importScripts("jadwal-aturan.js");
(function (root, pabrik) {
  if (typeof module === "object" && module.exports) module.exports = pabrik(require("./jadwal-aturan.js"));
  else root.JadwalSusun = pabrik(root.JadwalAturan);
})(typeof self !== "undefined" ? self : this, function (A) {
  "use strict";
  const DASAR = { 3: 60, 2: 2.5, 1: 0.8 }, MAKS = 160, JUMLAH = A.ATURAN.length;
  /** Biaya satu pelanggaran: menurut tingkatnya, lalu sedikit lebih besar untuk aturan yang urutannya lebih atas. */
  const bobot = (xs, awalan) => xs.reduce((n, m) => n + DASAR[m.tk] * (1.4 - (0.4 * A.PETA_ATURAN.get(awalan + m.jenis).urut) / JUMLAH), 0);
  const acak = (benih) => { let s = benih >>> 0; return () => { s = (s + 0x6d2b79f5) | 0; let t = Math.imul(s ^ (s >>> 15), 1 | s); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; };

  /** S = { pos, bebas, opsi(k), biaya(k, p), keras(k, p), pasang(k, p), lepas(k), hitung(), rapikan() }.
      biaya(k, p) = tambahan biaya bila k (sedang tidak di papan) diletakkan di p, jadi jumlahnya selalu tepat. */
  function mesin(S, { benih = Date.now(), batas = 45000, putaran = 6000, sabar = 9000 } = {}) {
    const rnd = acak(benih), pilih = (xs) => xs[Math.floor(rnd() * xs.length)], { pos, bebas } = S;
    const opsi = new Map(bebas.map((k) => [k, S.opsi(k)])), bisa = bebas.filter((k) => opsi.get(k).length);
    const awal = bisa.map((k) => [k, opsi.get(k).length + rnd()]).sort((a, b) => b[1] - a[1]).map((x) => x[0]);   // diambil dari belakang: pilihan tersedikit lebih dulu
    let total = 0, nilai = Infinity, terbaik = [], baru = false, hasil = null, pakai = 0, membaik = 0, mulai = 0, panas = 2.5, antre = [], usai = !bisa.length;
    function cari(k) {
      const os = opsi.get(k), n = Math.min(MAKS, os.length); let b = null, c = Infinity, r = Infinity;
      for (let i = 0; i < n; i++) { const o = os.length <= MAKS ? os[i] : pilih(os), x = S.biaya(k, o), y = x + rnd() * 0.05; if (y < r) { r = y; c = x; b = o; } }
      return [b, c];
    }
    const catat = (t) => { if (total >= nilai - 1e-6) return; if (nilai - total > 0.3) membaik = t; nilai = total; terbaik = bisa.map((k) => [k, pos.get(k)]); baru = true; };
    const kembali = () => { bisa.forEach((k) => S.lepas(k)); terbaik.forEach(([k, p]) => S.pasang(k, p)); total = nilai; };
    function satu(t) {
      if (awal.length) { const k = awal.pop(), [p, c] = cari(k); S.pasang(k, p); total += c; if (!awal.length) { mulai = t; catat(t); } return; }
      if (t - mulai > putaran) { kembali(); mulai = t; panas = 1.2; }                                    // putaran baru: mulai lagi dari yang terbaik
      if (!antre.length) antre = bisa.map((k) => [k, rnd()]).sort((a, b) => a[1] - b[1]).map((x) => x[0]);
      const k = antre.pop(), lama = pos.get(k); S.lepas(k);
      const cl = S.biaya(k, lama); if (cl < 0.35 && rnd() < 0.85) { S.pasang(k, lama); return; }          // sudah baik: biasanya dilewati
      const [p, c] = cari(k), suhu = panas * (0.03 / panas) ** Math.min(1, (t - mulai) / putaran);
      if (c <= cl || rnd() < Math.exp((cl - c) / suhu)) { S.pasang(k, p); total += c - cl; catat(t); } else S.pasang(k, lama);
    }
    const keadaan = () => { if (baru) { const kini = bisa.map((k) => [k, pos.get(k)]), t = total; kembali(); hasil = S.hitung(); bisa.forEach((k) => S.lepas(k)); kini.forEach(([k, p]) => S.pasang(k, p)); total = t; baru = false; } return { ...hasil, detik: pakai / 1000, batas: batas / 1000, usai }; };
    return {
      /** Bekerja selama ms, lalu kembali supaya pesan lain bisa diterima. */
      langkah(ms) {
        const t0 = Date.now(); let t = t0;
        while (!usai && t - t0 < ms) { for (let i = 0; i < 3; i++) satu(pakai + t - t0); t = Date.now(); }
        pakai += t - t0;
        if (usai || awal.length) return { usai, detik: pakai / 1000, batas: batas / 1000 };
        const s = keadaan(); usai = pakai >= batas || pakai - membaik > (s.keras + s.lunak + s.imbauan ? sabar : 2500); s.usai = usai; return s;
      },
      berhenti() { usai = true; },
      tuntas() {
        while (awal.length) satu(pakai);
        if (bisa.length) kembali();
        const keluar = [];                                                                              // masih melanggar aturan wajib: keluarkan, lalu coba sekali lagi di tempat yang bersih
        for (;;) { let x = null, n = 0; bisa.forEach((k) => { const p = pos.get(k), c = p ? S.keras(k, p) : 0; if (c > n) { n = c; x = k; } }); if (!x) break; S.lepas(x); keluar.push(x); }
        keluar.reverse().forEach((k) => { let b = null, n = Infinity; opsi.get(k).forEach((o) => { const c = S.keras(k, o) ? Infinity : S.biaya(k, o); if (c < n) { n = c; b = o; } }); if (b) S.pasang(k, b); });
        if (S.rapikan) S.rapikan();
        return { letak: bebas.filter((k) => pos.has(k)).map((k) => [k, pos.get(k)]), sisa: bebas.filter((k) => !pos.has(k)) };
      },
    };
  }

  /* ------------------------------------------------------------------ papan kuliah
     awal = Map blok → letak yang sudah ada. ulang: semua yang tidak terkunci disusun lagi; kalau tidak, yang sudah di papan tetap. */
  const LUAR = /terestris|gnss|hidrografi|topografi|lapangan/i;                                          // praktikum yang dikerjakan di lapangan, bukan di laboratorium
  function kuliah(K, awal, { ulang = false, izin = null, ...lain } = {}) {
    const pos = new Map(), bebas = [], beban = new Map(), saudara = new Map();
    const wajib = (b) => !A.pilihan(b.sifat) && !!b.m.ke, kelompok = (b) => b.kel || [...(K.dasar.get(b.kohor) || ["-"])];
    const isiBeban = (k, n) => { const b = K.blok.get(k), h = pos.get(k).h; if (wajib(b)) kelompok(b).forEach((l) => { const g = `${b.kohor}|${l}|${h}`; beban.set(g, (beban.get(g) || 0) + n * b.lama); }); };
    const pasang = (k, p) => { pos.set(k, p); isiBeban(k, 1); }, lepas = (k) => { if (pos.has(k)) { isiBeban(k, -1); pos.delete(k); } };
    K.blok.forEach((b, k) => { saudara.set(b.kelas, [...(saudara.get(b.kelas) || []), k]); const p = awal.get(k); if (p && (p.k || !ulang)) pasang(k, p); else bebas.push(k); });
    const ada = [...K.ruang.values()].filter((r) => r.aktif), kelas = ada.filter((r) => r.kelompok === "kuliah"), lab = ada.filter((r) => r.kelompok === "lab"), lapangan = ada.filter((r) => r.gedung === "Luar ruang"), sglc = ada.filter((r) => r.luar && r.gedung !== "Luar ruang");
    const diLuar = (b) => b.jenis === "praktikum" && LUAR.test(b.judul) && lapangan.length > 0;
    const ruangUntuk = (b) => (diLuar(b) ? lapangan : b.jenis === "praktikum" ? lab : b.m.program === "S1" && b.m.ke && b.m.ke <= 2 && K.tk("sglc") && sglc.length ? sglc : kelas);
    const utama = new Map([...K.blok.values()].map((b) => [b.key, b.jenis === "teori" && kelas.some((r) => r.prioritas && r.prioritas.includes(b.m.program) && r.kapasitas >= b.kuota)]));
    function opsi(k) {
      const b = K.blok.get(k), rs = [...ruangUntuk(b).map((r) => r.kunci), null], out = [], hari = K.D.semester.sabtu ? 6 : 5;
      for (let h = 1; h <= hari; h++) for (let s = 1; s + b.lama <= 13; s++) {
        if (A.sendiri(K, b, { h, s, r: null }).some((m) => m.keras && m.jenis !== "tanparuang")) continue;
        rs.forEach((r) => { const p = { h, s, r, a: null, k: false }; if (!A.sendiri(K, b, p).some((m) => m.keras)) out.push(p); });
      }
      return out;
    }
    const penuh = (n) => Math.max(0, n - 8) * 0.2;
    /** Selera, selalu kalah oleh aturan: pertemuan sekelas di hari lain, sesi sore terakhir, ruang pas ukurannya, hari mahasiswa tidak terlalu penuh. */
    function selera(b, p) {
      const akhir = p.s + b.lama - 1, r = p.r ? K.ruang.get(p.r) : null; let n = akhir >= 11 ? 0.25 : akhir >= 10 ? 0.15 : 0;
      if (r) n += (r.bebas && !diLuar(b) ? 0.2 : 0) + (r.kapasitas ? 0.15 * Math.max(0, 1 - b.kuota / r.kapasitas) : 0) + (utama.get(b.key) && !(r.prioritas && r.prioritas.includes(b.m.program)) ? 0.25 : 0);
      saudara.get(b.kelas).forEach((x) => { const q = x !== b.key && pos.get(x); if (q) n += (q.h === p.h ? 1.5 : 0) + (q.r !== p.r ? 0.1 : 0); });
      if (wajib(b)) kelompok(b).forEach((l) => { const m = beban.get(`${b.kohor}|${l}|${p.h}`) || 0; n += penuh(m + b.lama) - penuh(m); });
      return n;
    }
    return mesin({ pos, bebas, opsi, pasang, lepas, keras: (k, p) => A.cekTaruh(K, pos, k, p, { izin }).keras.length,
      biaya: (k, p) => { const c = A.cekTaruh(K, pos, k, p, { izin }); return bobot(c.keras, "") + bobot(c.lunak, "") + bobot(c.imbauan, "") + selera(K.blok.get(k), p); },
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
    function biaya(k, p) {
      const c = cek(k, p), u = unit.get(k); let n = bobot(c.keras, "u_") + bobot(c.lunak, "u_") + bobot(c.imbauan, "u_"), isi = kursi(k);
      pos.forEach((q, x) => { if (x === k || q.t !== p.t) return; if (q.i === p.i) isi += kursi(x); if (unit.get(x).kohor === u.kohor) n += Math.abs(q.i - p.i) === 1 ? 0.35 : 0.25; });   // seangkatan sebisanya di hari berbeda, atau tidak berurutan
      return n + Math.max(0, isi - KURSI) / 20;
    }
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
      const pasangRuang = (m, s) => m.forEach((r, k) => pos.set(k, { ...s, r }));
      sel.forEach((s) => pasangRuang(coba(s)[0], s));
      bebas.filter((k) => pos.has(k) && !pos.get(k).r.length).forEach((k) => {
        const lama = pos.get(k); pos.delete(k); const batas = biaya(k, lama) + 0.6;
        const s = sel.filter((x) => !cek(k, x).keras.length).map((x) => [x, biaya(k, x)]).sort((a, b) => a[1] - b[1]).find(([x, c]) => c <= batas && !coba(x, k)[1]);
        if (s) pasangRuang(coba(s[0], k)[0], s[0]); else pos.set(k, lama);
      });
    }
    return mesin({ pos, bebas, rapikan, biaya, pasang: (k, p) => pos.set(k, p), lepas: (k) => pos.delete(k), keras: (k, p) => cek(k, p).keras.length,
      opsi: (k) => { const kosong = new Map(); return sel.filter((p) => !A.cekUjian(K, unit, kosong, at, k, p, izin).keras.some((m) => !SOAL_RUANG.has(m.jenis))); },
      hitung: () => { const h = A.periksaUjian(K, unit, pos, at, izin), n = (x) => h[x].filter((m) => !SOAL_RUANG.has(m.jenis)).length; return { keras: n("keras"), lunak: n("lunak"), imbauan: n("imbauan") }; } }, lain);
  }
  return { kuliah, ujian };
});

/* Percakapan dengan halaman: {jenis, D, awal, izin, ulang, aturan, letakKuliah} → {tipe:"maju"|"selesai"}; "berhenti" = pakai yang terbaik sejauh ini. */
if (typeof WorkerGlobalScope !== "undefined" && self instanceof WorkerGlobalScope) {
  let m = null;
  self.onmessage = ({ data }) => {
    if (data === "berhenti") { if (m) m.berhenti(); return; }
    const K = self.JadwalAturan.siapkan(data.D), o = { ulang: data.ulang, izin: data.izin, letakKuliah: data.letakKuliah };
    m = data.jenis === "kuliah" ? self.JadwalSusun.kuliah(K, data.awal, o) : self.JadwalSusun.ujian(K, data.awal, data.aturan, o);
    const putar = () => { const s = m.langkah(200); self.postMessage(s.usai ? { tipe: "selesai", ...m.tuntas() } : { tipe: "maju", ...s }); if (!s.usai) setTimeout(putar, 0); };
    putar();
  };
}
