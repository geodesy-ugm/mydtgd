/* ==========================================================================
   SICAPAI v2 — mesin hitung (tanpa DOM; diuji dengan Node: supabase/tests/uji_hitung_sicapai.js)
   Aturan SAMA dengan kolom generated database (private.cap_capaian / cap_persen) dan rumus sheet lama:
     capaian  = 'jumlah' → TW1+TW2+TW3+TW4 (=SUM) · 'maks' → nilai terbesar (=MAX); TW kosong diabaikan
     persen   = capaian / target (target 0 → 100 %) · tercapai = persen ≥ 100 % (tanpa pembulatan)
   ========================================================================== */
(function (root) {
  "use strict";

  const angka = (v) => (v === null || v === undefined || v === "" || Number.isNaN(Number(v)) ? null : Number(v));

  /** Capaian dari daftar nilai TW (null = belum diisi). */
  function capaian(cara, tw) {
    const ada = (tw || []).map(angka).filter((x) => x !== null);
    if (cara === "maks") return ada.length ? Math.max(...ada) : 0;
    return ada.reduce((a, b) => a + b, 0);
  }
  /** Rasio capaian/target (1 = 100 %). Target 0/kosong → 1. */
  function persen(cara, target, tw) {
    const t = angka(target) || 0;
    return t > 0 ? capaian(cara, tw) / t : 1;
  }
  const tercapai = (cara, target, tw) => persen(cara, target, tw) >= 1 - 1e-12;

  const twDari = (r) => [r.tw1, r.tw2, r.tw3, r.tw4];
  /** Hasil kumulatif sampai triwulan n (1–4); n kosong/0 = setahun penuh. */
  function sampai(r, n) {
    const tw = twDari(r).map((x, i) => (!n || i < n ? x : null));
    const c = capaian(r.cara_hitung, tw);
    const p = persen(r.cara_hitung, r.target, tw);
    return { capaian: c, persen: p, tercapai: p >= 1 - 1e-12 };
  }

  /** Status tampilan: "off" (tidak mungkin) | "ok" | "no". */
  function status(r, n) {
    if (r.tidak_mungkin) return "off";
    return sampai(r, n).tercapai ? "ok" : "no";
  }

  /** Ringkasan per bidang: {kode: {ok, no, off, total}} + total keseluruhan. */
  function ringkas(rows, n, bidangKode) {
    const out = { _semua: { ok: 0, no: 0, off: 0, total: 0 } };
    (bidangKode || []).forEach((b) => { out[b] = { ok: 0, no: 0, off: 0, total: 0 }; });
    rows.forEach((r) => {
      const s = status(r, n);
      const b = out[r.bidang] || (out[r.bidang] = { ok: 0, no: 0, off: 0, total: 0 });
      b[s]++; b.total++;
      out._semua[s]++; out._semua.total++;
    });
    return out;
  }

  /** Kunci pencocokan indikator lintas tahun: nama dinormalkan (penomoran berubah antar tahun). */
  const kunci = (nama) => String(nama || "").toLowerCase().replace(/[^a-z0-9≥<>=%]+/g, " ").trim();

  function fmtAngka(v, maxDes = 2) {
    const x = angka(v);
    if (x === null) return "—";
    return x.toLocaleString("id-ID", { maximumFractionDigits: maxDes });
  }
  function fmtNilai(v, satuan) {
    const x = angka(v);
    if (x === null) return "—";
    if (satuan === "rupiah") return "Rp" + x.toLocaleString("id-ID", { maximumFractionDigits: 0 });
    if (satuan === "persen") return fmtAngka(x) + "%";
    return fmtAngka(x);
  }
  /** Versi ringkas untuk sel tabel: Rupiah ≥ 1 juta → "Rp2,24 M" / "Rp850 jt". */
  function fmtRingkas(v, satuan) {
    const x = angka(v);
    if (x === null || satuan !== "rupiah" || Math.abs(x) < 1e6) return fmtNilai(v, satuan);
    if (Math.abs(x) >= 1e9) return "Rp" + (x / 1e9).toLocaleString("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + " M";
    return "Rp" + (x / 1e6).toLocaleString("id-ID", { maximumFractionDigits: 1 }) + " jt";
  }
  function fmtPersen(rasio) {
    const x = angka(rasio);
    if (x === null) return "—";
    return (x * 100).toLocaleString("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + "%";
  }
  /** Angka dari isian pengguna: terima "1.234,5" (Indonesia), "1234.5", "Rp 5.000.000". Kosong → null; salah → NaN. */
  function bacaIsian(s) {
    let t = String(s === null || s === undefined ? "" : s).trim().replace(/^rp\s*/i, "").replace(/\s+/g, "").replace(/%$/, "");
    if (!t) return null;
    if (/^-?\d{1,3}(\.\d{3})+(,\d+)?$/.test(t)) t = t.replace(/\./g, "").replace(",", ".");
    else if (/^-?\d+,\d+$/.test(t)) t = t.replace(",", ".");
    else if (/^-?\d{1,3}(,\d{3})+(\.\d+)?$/.test(t)) t = t.replace(/,/g, "");
    return /^-?\d+(\.\d+)?$/.test(t) ? Number(t) : NaN;
  }

  const api = { angka, capaian, persen, tercapai, sampai, status, ringkas, kunci, fmtAngka, fmtNilai, fmtRingkas, fmtPersen, bacaIsian, twDari };
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.HX = api;
})(typeof self !== "undefined" ? self : this);
