/* ==========================================================================
   SIRISMA — aturan skor SINTA di browser (pratinjau formulir & ringkasan).
   SAMA dengan database (sumber kebenaran):
   * Kontribusi PRIBADI dosen (private.sir_kontribusi, Sinta Score Simulator):
       peran = "single" bila satu-satunya penulis artikel, "first" bila penulis PERTAMA, "member" selain itu
       (corresponding author tidak mengubah peran). skor = skor_single / skor_first / skor_member · effort = indeksasi.effort
   * Skor PRODI (private.sir_prodi, "Metrics Score" SINTA): tiap artikel menambah indeksasi.bobot SEKALI untuk setiap prodi
     (S1/S2/S3) yang punya ≥1 dosen penulis ber-homebase prodi tsb.
   ========================================================================== */
(function (root) {
  "use strict";
  const PERAN_LABEL = { single: "Single author", first: "First author", member: "Member author" };

  /** Peran penulis ke-i (0-based) dalam daftar penulis berurut [{jenis, korespondensi}, …]. */
  function peran(penulis, i) {
    if (!penulis || penulis.length <= 1) return "single";
    return i === 0 ? "first" : "member";
  }
  function skorPeran(ind, p) {
    if (!ind) return 0;
    return Number(p === "single" ? ind.skor_single : p === "first" ? ind.skor_first : ind.skor_member) || 0;
  }
  /** Kontribusi tiap dosen: [{orang_id, kode, nama, homebase, kbk, peran, skor, effort}]. dosenById: orang_id → profil dosen. */
  function kontribusi(penulis, ind, dosenById) {
    const out = [];
    (penulis || []).forEach((p, i) => {
      if (p.jenis !== "dosen") return;
      const d = (dosenById && dosenById[p.orang_id]) || p;
      const pr = peran(penulis, i);
      out.push({ orang_id: p.orang_id, kode: d.kode || d.kode_dosen || "", nama: d.nama || p.nama || "", homebase: d.homebase || null,
                 kbk: d.kbk || null, peran: pr, skor: skorPeran(ind, pr), effort: ind ? Number(ind.effort) || 0 : 0 });
    });
    return out;
  }
  /** Skor prodi dari satu artikel: bobot indeksasi untuk tiap homebase dosen penulis (sekali per prodi). */
  function perProdi(kontrib, ind) {
    const r = { S1: 0, S2: 0, S3: 0 };
    const b = ind ? Number(ind.bobot) || 0 : 0;
    new Set((kontrib || []).map((k) => k.homebase)).forEach((hb) => { if (r[hb] !== undefined) r[hb] = b; });
    return r;
  }
  const api = { PERAN_LABEL, peran, skorPeran, kontribusi, perProdi };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  else root.SKOR = api;
})(typeof window !== "undefined" ? window : globalThis);
