// Uji: aturan skor di browser (sirisma/js/skor.js) = private.sir_kontribusi() di database, untuk semua artikel impor.
// Masukan: /tmp/sirisma_skor.json (lihat uji_skor_sirisma.sh). Jalankan: node supabase/tests/uji_skor_sirisma.js
const fs = require("fs");
const SKOR = require("../../sirisma/js/skor.js");
const d = JSON.parse(fs.readFileSync(process.argv[2] || "/tmp/sirisma_skor.json", "utf8"));
const ind = Object.fromEntries(d.indeksasi.map((x) => [x.kode, x]));
let n = 0, gagal = 0;
for (const a of d.artikel) {
  const js = SKOR.kontribusi(a.penulis, ind[a.indeksasi], null).map((k) => `${k.orang_id}|${k.peran}|${k.skor}`).sort();
  const dbk = a.kontribusi.map((k) => `${k.orang_id}|${k.peran}|${Number(k.skor)}`).sort();
  n += dbk.length;
  const pp = SKOR.perProdi(a.penulis.filter((x) => x.jenis === "dosen").map((x) => ({ homebase: x.homebase })), ind[a.indeksasi]);
  const jsP = Object.entries(pp).filter(([, v]) => v > 0).map(([k, v]) => `${k}=${v}`).sort().join(",");
  const dbP = (a.prodi || []).map((x) => `${x.homebase}=${Number(x.bobot)}`).sort().join(",");
  if (jsP !== dbP) { gagal++; console.log("BEDA PRODI", a.judul, jsP, dbP); }
  if (JSON.stringify(js) !== JSON.stringify(dbk)) { gagal++; console.log("BEDA", a.judul, js, dbk); }
}
console.log(`${d.artikel.length} artikel, ${n} kontribusi dosen + skor prodi tiap artikel dibandingkan, ${gagal} beda`);
if (gagal) process.exit(1);
console.log("SKOR JS = DATABASE");
