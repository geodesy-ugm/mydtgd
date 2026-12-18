// Uji mesin hitung SICAPAI (sicapai/js/hitung.js) terhadap kolom generated database.
// Jalankan setelah tests/db_sicapai.sh:  psql … -Atc "select json_agg(i) from sicapai.indikator i" > /tmp/sicapai_ind.json
//   node supabase/tests/uji_hitung_sicapai.js /tmp/sicapai_ind.json
const HX = require("../../sicapai/js/hitung.js");
const rows = JSON.parse(require("fs").readFileSync(process.argv[2] || "/tmp/sicapai_ind.json", "utf8"));
let ok = 0; const gagal = [];
const cek = (k, m) => { if (k) ok++; else gagal.push(m); };
for (const r of rows) {
  const tw = [r.tw1, r.tw2, r.tw3, r.tw4];
  const c = HX.capaian(r.cara_hitung, tw), p = HX.persen(r.cara_hitung, r.target, tw);
  cek(Math.abs(c - Number(r.capaian)) < 1e-6, `${r.periode} ${r.no}: capaian ${c} ≠ ${r.capaian}`);
  cek(Math.abs(p - Number(r.persen)) < 1e-6, `${r.periode} ${r.no}: persen ${p} ≠ ${r.persen}`);
  cek(HX.tercapai(r.cara_hitung, r.target, tw) === r.tercapai, `${r.periode} ${r.no}: status`);
  const s = HX.sampai(r, 4);
  cek(Math.abs(s.capaian - c) < 1e-9, `${r.periode} ${r.no}: s.d. TW4 = setahun`);
}
// isian angka gaya Indonesia
[["1.234,5", 1234.5], ["37,94", 37.94], ["37.94", 37.94], ["Rp 5.500.000.000", 5.5e9], ["5,500,000", 5.5e6], ["", null], ["12a", NaN], ["99%", 99]]
  .forEach(([t, v]) => { const x = HX.bacaIsian(t); cek(Number.isNaN(v) ? Number.isNaN(x) : x === v, `bacaIsian(${t}) = ${x}`); });
cek(HX.fmtNilai(5004933546, "rupiah") === "Rp5.004.933.546", "format Rupiah");
cek(HX.fmtRingkas(5004933546, "rupiah") === "Rp5,00 M", "format Rupiah ringkas");
cek(HX.fmtPersen(1.857142857) === "185,71%", "format persen");
cek(HX.capaian("maks", [null, null, null, null]) === 0 && HX.persen("jumlah", 0, [0]) === 1, "kosong → 0; target 0 → 100%");
console.log(`${ok} pemeriksaan hitung lulus, ${gagal.length} gagal`); gagal.slice(0, 20).forEach((g) => console.log("  GAGAL:", g));
process.exit(gagal.length ? 1 : 0);
