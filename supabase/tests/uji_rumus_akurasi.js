#!/usr/bin/env node
/* Uji rumus AKURASI (Node): semua rumus_indikator (kolom Q) harus bisa dikompilasi & mengembalikan angka 0–4,
   rumus_kriteria (kolom R) valid, dan 4 simulasi lama dihitung ulang dengan mesin baru (akurasi/js/hitung.js)
   harus menghasilkan Total_Skor & Hasil_Akreditasi yang sama dengan yang tersimpan di spreadsheet Transaksi.
   Pakai: node supabase/tests/uji_rumus_akurasi.js <dump.json>
   dump.json dibuat: psql … -Atc "select json_build_object('lamtek',(select json_agg(l order by jenjang,urutan) from akurasi.lamtek l),
                     'simulasi',(select json_agg(s) from akurasi.simulasi s))" > /tmp/akurasi_dump.json */
"use strict";
const fs = require("fs");
const path = require("path");
const H = require(path.join(__dirname, "../../akurasi/js/hitung.js"));
const dump = JSON.parse(fs.readFileSync(process.argv[2] || "/tmp/akurasi_dump.json", "utf8"));
let n = 0; const gagal = [];
const cek = (k, m) => { n++; if (!k) gagal.push(m); };

const lamtek = dump.lamtek;
lamtek.filter((r) => r.tipe === "Kuantitatif").forEach((r) => {
  let f = null;
  try { f = new Function("variabel", r.rumus_indikator); } catch (e) { cek(false, `${r.id} rumus tidak bisa dikompilasi: ${e.message}`); return; }
  cek(true, "");
  // nilai nol, nilai wajar, dan nilai besar → harus angka 0..4 tanpa galat
  [0, 1, 7, 50, 1e9].forEach((x) => {
    const vars = {}; r.var_kuantitatif.forEach((k) => { vars[k] = x; });
    const h = H.nilaiKuantitatif(r, vars);
    cek(h.galat === null && h.nilai >= 0 && h.nilai <= 4, `${r.id} vars=${x} → ${JSON.stringify(h)}`);
  });
  // setiap variabel yang dipakai rumus harus terdaftar di var_kuantitatif (kolom P)
  const dipakai = (r.rumus_indikator.match(/let\s*\{([^}]*)\}\s*=\s*variabel/) || [, ""])[1].split(",").map((s) => s.trim()).filter(Boolean);
  dipakai.forEach((v) => cek(r.var_kuantitatif.includes(v), `${r.id}: variabel ${v} dipakai rumus tetapi tidak ada di Var_Kuantitatif`));
});

// Contoh angka dari pedoman (kolom K) — pastikan rumus tersimpan utuh
const byId = Object.fromEntries(lamtek.map((r) => [r.id, r]));
const eq = (a, b) => Math.abs(a - b) < 1e-9;
cek(eq(H.nilaiKuantitatif(byId.LAMTEK_S1_0008, { N1: 10, N2: 10, N3: 10, NDTPS: 10 }).nilai, 3), "S1_0008 RK=3 → 3");
cek(eq(H.nilaiKuantitatif(byId.LAMTEK_S1_0010, { BOP: 20000000 }).nilai, 4), "S1_0010 BOP 20 jt → 4");
cek(eq(H.nilaiKuantitatif(byId.LAMTEK_S1_0010, { BOP: 10000000 }).nilai, 2), "S1_0010 BOP 10 jt → 2");
cek(eq(H.nilaiKuantitatif(byId.LAMTEK_S1_0026, { MS: 4 }).nilai, 4), "S1_0026 MS 4 → 4");
cek(eq(H.nilaiKuantitatif(byId.LAMTEK_S1_0026, { MS: 6 }).nilai, 19 / 7), "S1_0026 MS 6 → 19/7");
cek(eq(H.nilaiKuantitatif(byId.LAMTEK_S1_0031, { KBK: 30 }).nilai, 2), "S1_0031 KBK 30% → 2");

// rumus kriteria: semua simbol yang dirujuk ada di kriteria tsb.
const grupAll = {};
["S1", "S2", "S3"].forEach((j) => { grupAll[j] = H.kelompokkan(lamtek.filter((r) => r.jenjang === j)); });
Object.values(grupAll).flat().forEach((g) => {
  if (!g.rumus_kriteria) { cek(g.indikator.length === 1 || g.indikator.every((i) => !i.simbol), `${g.id_kriteria}: >1 indikator bersimbol tanpa rumus_kriteria`); return; }
  const sim = (g.rumus_kriteria.match(/\b[IVX]+\b/g) || []);
  sim.forEach((s) => cek(g.indikator.some((i) => i.simbol === s), `${g.id_kriteria}: simbol ${s} tidak ada`));
  const st = {}; g.indikator.forEach((i) => { st[i.id] = { nilai: 4 }; });
  cek(eq(H.nilaiKriteria(g, st), 4), `${g.id_kriteria}: semua indikator 4 → kriteria 4 (dapat ${H.nilaiKriteria(g, st)})`);
  cek(g.bobot > 0, `${g.id_kriteria}: bobot kosong`);
});

// Hitung ulang simulasi lama
(dump.simulasi || []).filter((s) => s.instrumen === "LAMTEK").forEach((s) => {
  const rows = lamtek.filter((r) => r.jenjang === s.jenjang);
  const st = {}; rows.forEach((r) => { st[r.id] = s.detail[r.id] || { nilai: 0 }; });
  const h = H.hitungLamtek(rows, st);
  cek(Math.abs(h.total - Number(s.total_skor)) < 0.005, `${s.kode}: total ${h.total.toFixed(2)} ≠ tersimpan ${s.total_skor}`);
  cek(h.prediksi.label === s.hasil, `${s.kode}: prediksi ${h.prediksi.label} ≠ tersimpan ${s.hasil}`);
  console.log(`  ${s.kode} ${s.nama}: ${h.total.toFixed(2)} (${h.prediksi.label}) — tersimpan ${s.total_skor} (${s.hasil})`);
});

// Skor maksimum (semua 4) per jenjang
Object.entries(grupAll).forEach(([j, g]) => {
  const rows = lamtek.filter((r) => r.jenjang === j); const st = {}; rows.forEach((r) => { st[r.id] = { nilai: 4 }; });
  console.log(`  Skor maksimum ${j}: ${H.hitungLamtek(rows, st, g).total.toFixed(2)}`);
});

// Referensi
cek(H.pecahReferensi("2a1|https://x.y/a, 2a2|https://x.y/b").length === 2, "pecahReferensi 2 item");
cek(H.pecahReferensi("A|javascript:alert(1)")[0].url === null, "pecahReferensi menolak non-https");
cek(JSON.stringify(H.hitungTS("2029-03-31")) === JSON.stringify({ ts: "2027/2028", ts1: "2026/2027", ts2: "2025/2026" }), "TS IABEE");

console.log(`${n - gagal.length}/${n} pemeriksaan rumus lulus`);
gagal.slice(0, 40).forEach((g) => console.log("  GAGAL:", g));
process.exit(gagal.length ? 1 : 0);
