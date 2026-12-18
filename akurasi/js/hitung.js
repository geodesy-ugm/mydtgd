/* ==========================================================================
   AKURASI v2 — mesin hitung simulasi (tanpa DOM; dipakai browser & uji Node)
   --------------------------------------------------------------------------
   Logika sama dengan simulator lama (03_simulatorlamtek.js / 02_simulatoriabee.js):
   * Nilai indikator kuantitatif = new Function("variabel", rumus_indikator)(vars), dibatasi 0–4 (NaN → 0).
   * Nilai kriteria = rumus_kriteria (simbol I/II/III diganti nilai indikator) atau nilai indikator pertama;
     dibatasi maks 4. Skor kriteria = nilai × bobot (bobot baris pertama kriteria).
   * Prediksi LAMTEK: ≥361 & semua syarat unggul > 3,5 → Unggul 5 tahun; ≥331 & > 3,0 → Unggul 3 tahun;
     ≥200 → Terakreditasi; selain itu Tidak Terakreditasi.
   * Prediksi IABEE: ada D → Not accredited; ada W → 2 tahun (interim); ada A/C → 5 tahun.
   Perbaikan dibanding versi lama:
   * Total skor dihitung dari SEMUA kriteria (dulu ikut tersaring filter tampilan sehingga total berubah).
   * NDTPS/NM global dimasukkan sebagai angka (dulu kadang terisi elemen <input> → nilai salah).
   * rumus_kriteria hanya dievaluasi bila setelah substitusi berisi angka & operator saja.
   ========================================================================== */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.AkurasiHitung = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  const fnCache = new Map();
  const angka = (v) => { const x = typeof v === "number" ? v : parseFloat(v); return Number.isFinite(x) ? x : 0; };
  const batas = (x, lo, hi) => Math.min(hi, Math.max(lo, x));

  /** Kelompokkan indikator berurutan per id_kriteria (rowspan tabel). rows sudah urut. */
  function kelompokkan(rows) {
    const out = [];
    let cur = null;
    rows.forEach((r) => {
      if (!cur || r.id_kriteria !== cur.id_kriteria) {
        cur = {
          id_kriteria: r.id_kriteria, no: r.no, kelompok: r.kelompok, bagian: r.bagian, sub_bagian: r.sub_bagian,
          kriteria: r.kriteria, bobot: angka(r.bobot), rumus_kriteria: r.rumus_kriteria, indikator: [],
        };
        out.push(cur);
      }
      cur.indikator.push(r);
    });
    return out;
  }

  function kompilasi(rumus) {
    if (!fnCache.has(rumus)) {
      let f = null;
      try { f = new Function("variabel", rumus); } catch (e) { f = null; } // eslint-disable-line no-new-func
      fnCache.set(rumus, f);
    }
    return fnCache.get(rumus);
  }

  /** Nilai indikator kuantitatif dari variabel. Variabel yang belum diisi = 0. Mengembalikan {nilai, galat}. */
  function nilaiKuantitatif(ind, vars) {
    if (!ind.rumus_indikator) return { nilai: 0, galat: "Rumus kosong" };
    const f = kompilasi(ind.rumus_indikator);
    if (!f) return { nilai: 0, galat: "Rumus tidak valid" };
    const v = {};
    (ind.var_kuantitatif || []).forEach((k) => { v[k] = angka(vars && vars[k]); });
    try {
      const x = f(v);
      return { nilai: Number.isFinite(x) ? batas(x, 0, 4) : 0, galat: null };
    } catch (e) {
      return { nilai: 0, galat: e.message };
    }
  }

  const reEsc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  /** Nilai kriteria (sebelum dikali bobot), maks 4. state[id] = { nilai } */
  function nilaiKriteria(g, state) {
    const nil = (ind) => angka(state[ind.id] && state[ind.id].nilai);
    if (!g.rumus_kriteria) return Math.min(4, nil(g.indikator[0]));
    let ex = g.rumus_kriteria;
    g.indikator.filter((i) => i.simbol).sort((a, b) => b.simbol.length - a.simbol.length).forEach((i) => {
      ex = ex.replace(new RegExp("\\b" + reEsc(i.simbol) + "\\b", "g"), String(nil(i)));
    });
    if (!/^[0-9.+\-*/() eE]+$/.test(ex)) return 0;
    try {
      const x = new Function("return (" + ex + ");")(); // eslint-disable-line no-new-func
      return Number.isFinite(x) ? Math.min(4, x) : 0;
    } catch (e) {
      return 0;
    }
  }

  /** Ringkasan simulasi LAMTEK: skor per kriteria, total, prediksi. */
  function hitungLamtek(rows, state, grup) {
    const groups = grup || kelompokkan(rows);
    let total = 0;
    const perKriteria = {};
    groups.forEach((g) => {
      const n = nilaiKriteria(g, state);
      const s = n * g.bobot;
      perKriteria[g.id_kriteria] = { nilai: n, skor: s };
      total += s;
    });
    let minUnggul = 4, adaUnggul = false;
    rows.forEach((r) => {
      if (!r.syarat_unggul) return;
      adaUnggul = true;
      const v = angka(state[r.id] && state[r.id].nilai);
      if (v < minUnggul) minUnggul = v;
    });
    if (!adaUnggul) minUnggul = 4;
    return { total, perKriteria, minUnggul, prediksi: prediksiLamtek(total, minUnggul) };
  }

  function prediksiLamtek(total, minUnggul) {
    if (total >= 361 && minUnggul > 3.5) return { kode: "unggul5", label: "UNGGUL 5 TAHUN", catatan: "Syarat unggul terpenuhi (> 3,5)" };
    if (total >= 331 && minUnggul > 3.0) return { kode: "unggul3", label: "UNGGUL 3 TAHUN", catatan: "Syarat unggul terpenuhi (> 3,0)" };
    if (total >= 200) {
      return { kode: "terakreditasi", label: "TERAKREDITASI",
        catatan: total >= 331 ? "Gagal syarat unggul (ada indikator syarat unggul ≤ 3,0)" : "" };
    }
    return { kode: "tidak", label: "TIDAK TERAKREDITASI", catatan: "" };
  }

  /** Prediksi IABEE dari state[id] = { nilai: 'A'|'C'|'W'|'D'|'' } */
  function hitungIabee(items, state) {
    const n = { A: 0, C: 0, W: 0, D: 0, kosong: 0 };
    items.forEach((it) => {
      const v = state[it.id] && state[it.id].nilai;
      if (v === "A" || v === "C" || v === "W" || v === "D") n[v] += 1; else n.kosong += 1;
    });
    let p;
    if (n.D) p = { kode: "tidak", label: "NOT ACCREDITED", catatan: "Ditemukan Deficiency" };
    else if (n.W) p = { kode: "interim", label: "ACCREDITED – 2 YEARS", catatan: "Interim diperlukan (ada Weakness)" };
    else if (n.A + n.C) {
      p = n.kosong
        ? { kode: "proyeksi", label: "ACCREDITED – 5 YEARS (PROYEKSI)", catatan: `${n.kosong} item belum dievaluasi` }
        : { kode: "penuh", label: "ACCREDITED – FULL 5 YEARS", catatan: "" };
    } else p = { kode: "kosong", label: "BELUM ADA PENILAIAN", catatan: "" };
    return { jumlah: n, prediksi: p };
  }

  /** Tahun akademik TS dari tanggal berakhir akreditasi (logika lama: berakhir ≥ Agustus → TS berakhir tahun itu). */
  function hitungTS(tglIso) {
    const d = new Date(String(tglIso) + "T00:00:00");
    if (Number.isNaN(d.getTime())) return null;
    const akhir = d.getMonth() >= 7 ? d.getFullYear() : d.getFullYear() - 1;
    return { ts: `${akhir - 1}/${akhir}`, ts1: `${akhir - 2}/${akhir - 1}`, ts2: `${akhir - 3}/${akhir - 2}` };
  }

  /** Pisahkan referensi "label|url, label|url, url" → [{label, url|null}] (format kolom J / G spreadsheet). */
  function pecahReferensi(teks) {
    if (!teks) return [];
    return String(teks).split(",").map((s) => s.trim()).filter(Boolean).map((s) => {
      let label = s, url = null;
      const i = s.indexOf("|");
      if (i >= 0) { label = s.slice(0, i).trim(); url = s.slice(i + 1).trim(); }
      else if (/^https?:\/\//i.test(s)) { label = "Buka tabel"; url = s; }
      if (url && !/^https:\/\/[^\s<>"]+$/.test(url)) url = null;
      return { label: label || "Tautan", url };
    });
  }

  return { kelompokkan, nilaiKuantitatif, nilaiKriteria, hitungLamtek, prediksiLamtek, hitungIabee, hitungTS, pecahReferensi, angka };
});
