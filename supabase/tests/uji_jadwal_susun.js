// Uji mesin "Susun otomatis" (pesanruang/js/jadwal-susun-mesin.js) dengan departemen rekaan, tanpa database:
//   node supabase/tests/uji_jadwal_susun.js
// Aturannya sendiri diuji di uji_jadwal_aturan.js (halaman = database); di sini: hasil susunan mematuhi aturan itu.
"use strict";
const path = require("path"), assert = require("assert"), js = (f) => require(path.join(__dirname, "../../pesanruang/js/", f)), A = js("jadwal-aturan.js"), S = js("jadwal-susun-mesin.js");
let n = 0; const ok = (b, teks) => { assert(b, "GAGAL: " + teks); n++; console.log("OK ", teks); };
const SLOT = [["07:15", "08:05"], ["08:05", "08:55"], ["09:00", "09:50"], ["09:50", "10:40"], ["10:40", "11:30"], ["11:30", "12:20"], ["13:00", "13:50"], ["13:50", "14:40"], ["14:40", "15:30"], ["15:35", "16:25"], ["16:25", "17:15"], ["17:15", "18:05"]].map(([mulai, selesai], i) => ({ no: i + 1, mulai, selesai }));
const ATUR = { bracket: [{ mk: "Kalkulus", hari: [2, 4], sesi: 1, mulai: "07:00" }, { mk: "Fisika Dasar", hari: [1, 3], sesi: 1, mulai: "07:00" }], iup: false, kosong: [{ hari: 5, mulai: "09:00", selesai: "11:00", ket: "RKD" }], ruang: { "III.3": ["IUP", "S2", "MBR", "S3"] } };
const R = (kode, kapasitas, kelompok = "kuliah") => ({ kode, nama: kode, kapasitas, kelompok });
/** Departemen rekaan: semester 1, 3, 5, 7 masing-masing 7 MK wajib (A dan B), 6 MK pilihan, 4 MK S2, 3 IUP, praktikum lab dan lapangan. */
function buat(o = {}) {
  const mk = [], kelas = [], dosen = Array.from({ length: 24 }, (_, i) => ({ id: "d" + i, kode: "D" + i, nama: "Dosen " + i })); let u = 0;
  const tambah = (nama, program, ke, sifat, label, kuota, pola, jenis = "teori") => { const id = "m" + mk.length; mk.push({ id, program, ke, sifat, nama, kode: id, kurikulum: "x", sks: 2, sks_teori: jenis === "teori" ? 2 : 0, sks_praktikum: jenis === "teori" ? 0 : 1, ujian: jenis === "teori" }); label.forEach((l) => kelas.push({ id: `${id}${l}`, mk: id, jenis, label: l, kuota, pola, peserta: null, dosen: ["d" + (u++ % 24)], luar: null, judul: `${nama} ${l}` })); };
  [1, 3, 5, 7].forEach((ke) => { for (let i = 0; i < 7; i++) tambah(ke === 1 && i === 0 ? "Kalkulus" : ke === 1 && i === 1 ? "Fisika Dasar" : `Wajib ${ke}.${i}`, "S1", ke, "W", ["A", "B"], 70, i % 3 === 2 && ke > 1 ? [2, 1] : [2]); });
  for (let i = 0; i < 6; i++) tambah(`Pilihan ${i}`, "S1", i < 3 ? 5 : 7, "P", ["A"], 60, [2]);
  for (let i = 0; i < 4; i++) tambah(`Magister ${i}`, "S2", 1, "W", ["A"], 40, [2, 1]);
  for (let i = 0; i < 3; i++) tambah(`IUP ${i}`, "IUP", 3, "W", ["IUP"], 15, [2]);
  tambah("Praktikum Survei Terestris I", "S1", 1, "W", ["A", "B"], 70, [3], "praktikum"); tambah("Praktikum Fotogrametri", "S1", 3, "W", ["A", "B"], 70, [3], "praktikum");
  const D = { slot: SLOT, semester: { kode: "2027-1", slot_tutup: [506], sabtu: false, aturan: { ...ATUR, ...(o.aturan || {}) }, bawaan: {} }, mk, kelas, dosen,
    ruang: [R("1.1", 80), R("III.2", 80), R("III.3", 45), R("III.5", 80), R("III.6", 190), R("III.7", 12), R("Lab Komputer", 75, "lab"), R("RS.1", 44, "sidang")],
    ruang_luar: [{ id: "s0", nama: "SGLC (ruang menyusul)", gedung: "SGLC", kapasitas: null, jatah: [], bebas: true }, { id: "lap", nama: "Lapangan", gedung: "Luar ruang", kapasitas: null, jatah: [], bebas: true }] };
  if (o.ubah) o.ubah(D); return A.siapkan(D);
}
const jalan = (m) => { while (!m.langkah(150).usai); return m.tuntas(); }, CEPAT = { benih: 7, batas: 15000, langkahPerKotak: 500, lamaPutaran: 5000, putaranSabar: 1 };
const jadi = (awal, h) => { const p = new Map(awal); h.letak.forEach(([k, x]) => p.set(k, x)); return p; };

/* kuliah: papan kosong */
let K = buat(), h = jalan(S.kuliah(K, new Map(), CEPAT)), pos = new Map(h.letak), c = A.periksa(K, pos);
ok(h.sisa.length === 0 && pos.size === K.blok.size, `papan kosong: ${pos.size} pertemuan mendapat tempat`);
ok(!c.keras.length && !c.lunak.length && !c.imbauan.length, `semua aturan terpenuhi (${c.keras.length}/${c.lunak.length}/${c.imbauan.length})`);
const B = (nama) => [...K.blok.values()].filter((b) => b.m.nama === nama).map((b) => pos.get(b.key));
ok(B("Kalkulus").every((p) => [2, 4].includes(p.h) && p.s <= 2) && B("Fisika Dasar").every((p) => [1, 3].includes(p.h) && p.s <= 2), "MK bersama FT di hari dan sesi pastinya");
ok([...pos].every(([k, p]) => { const b = K.blok.get(k); return b.m.ke > 1 || b.m.program !== "S1" || b.jenis === "praktikum" || p.r === "L:s0"; }) && B("Praktikum Survei Terestris I").every((p) => p.r === "L:lap") && B("Praktikum Fotogrametri").every((p) => p.r === "D:Lab Komputer"), "tahun pertama di SGLC, survei di Lapangan, praktikum lain di laboratorium");
ok([...K.blok.values()].every((a) => [...K.blok.values()].every((b) => a === b || a.kelas !== b.kelas || pos.get(a.key).h !== pos.get(b.key).h)), "dua pertemuan kelas yang sama tidak di hari yang sama");
ok(![...pos.values()].some((p) => p.r === "D:RS.1"), "ruang sidang tidak dipakai kuliah");

/* banyaknya kemungkinan susunan: dihitung ulang dengan cara lambat (setiap hari x slot x ruang ditanyakan ke JadwalAturan) */
{
  const m = S.kuliah(K, new Map(), CEPAT), sglc = [...K.ruang.values()].filter((r) => r.luar && r.gedung === "SGLC"), kelas = [...K.ruang.values()].filter((r) => r.kelompok === "kuliah"), lab = [...K.ruang.values()].filter((r) => r.kelompok === "lab"), lap = [...K.ruang.values()].filter((r) => r.gedung === "Luar ruang");
  let log = 0; K.blok.forEach((b) => { let x = 0; const diLap = A.keLapangan(b), rs = diLap ? lap : b.jenis === "praktikum" ? lab : b.m.sglc ? sglc : kelas, arah = diLap ? [...kelas.filter((r) => r.briefing).map((r) => r.kode), null] : [null];
    for (let d = 1; d <= 5; d++) for (let s = 1; s + b.lama <= 13; s++) for (const r of rs) for (const a of arah) if (!A.sendiri(K, b, { h: d, s, r: r.kunci, a, k: false }).some((q) => q.keras)) x++; log += Math.log10(x); });
  ok(Math.abs(m.kemungkinan.log - log) < 1e-6 && m.kemungkinan.kotak === K.blok.size && log > 50, `kemungkinan susunan: 10^${log.toFixed(1)} untuk ${K.blok.size} pertemuan, sama dengan hitungan satu per satu`);
  const pos = new Map(h.letak), kunci = new Map([...pos].map(([k, p], i) => [k, { ...p, k: i > 2 }])), sisa = S.kuliah(K, kunci, { ...CEPAT, ulang: true }); ok(sisa.kemungkinan.kotak === 3 && sisa.kemungkinan.log < 9, `hanya kotak yang disusun yang dihitung (3 kotak: 10^${sisa.kemungkinan.log.toFixed(1)})`);
  while (!m.langkah(50).usai) if (m.ditimbang > 1e5) m.berhenti(); ok(m.ditimbang > 1e5, "jumlah susunan yang ditimbang ikut dilaporkan");
}

/* istirahat: paling banyak 3 kelas sehari dan selalu ada jeda, mahasiswa maupun dosen (sudah termasuk "semua aturan terpenuhi" di atas; dihitung ulang di sini tanpa mesin aturan) */
{
  const hari = new Map(), langgar = []; pos.forEach((p, k) => { const b = K.blok.get(k); [...(b.kel || ["A", "B"]).map((l) => `${b.m.program}${b.m.ke}${l}`), ...b.dosen].forEach((g) => { const x = `${g}|${p.h}`; if (!hari.has(x)) hari.set(x, []); hari.get(x).push([p.s, p.s + b.lama, b.kelas]); }); });
  hari.forEach((xs, g) => { xs.sort((a, b) => a[0] - b[0]); if (new Set(xs.map((x) => x[2])).size > 3) langgar.push(`${g} > 3`); xs.forEach((x, i) => { const y = xs[i + 1]; if (y && y[2] !== x[2] && y[0] - x[1] < 1 && x[1] !== 7) langgar.push(`${g} tanpa jeda`); }); });
  ok(!langgar.length, `paling banyak 3 kelas sehari dan selalu ada jeda, untuk ${hari.size} hari-kelompok mahasiswa dan dosen ${langgar.slice(0, 3)}`);
}
/* biaya cepat (tabel) = penilaian JadwalAturan, pada letak acak dan aturan acak */
{
  let s = 11; const r = () => ((s = (s * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff), pilih = (xs) => xs[Math.floor(r() * xs.length)], DASAR = { 3: 300, 2: 12, 1: 3.5 }, tetap = new Set(["dosen", "mahasiswa", "ruang", "jam"]); let n = 0, beda = 0;
  for (let u = 0; u < 12; u++) {
    const acakTk = Object.fromEntries(A.ATURAN.filter((a) => !a.tetap).map((a) => [a.id, Math.floor(r() * 4)])), ist = { maks: pilih([1, 2, 3]), maks_dosen: pilih([1, 2]), jeda: pilih([0, 20, 40, 50, 100]) }, K1 = buat({ aturan: { tingkat: acakTk, istirahat: ist } }), K0 = buat({ aturan: { tingkat: Object.fromEntries(Object.keys(acakTk).map((a) => [a, 0])), istirahat: ist } });
    const S1 = S.kuliah(K1, new Map(), { bahan: true }), S0 = S.kuliah(K0, new Map(), { bahan: true }), nilai = (K) => { const h = A.periksa(K, S1.pos), x = { t: 0, l: 0 }; [...h.keras, ...h.lunak, ...h.imbauan].forEach((m) => { const b = DASAR[m.tk] * (1.4 - (0.4 * A.PETA_ATURAN.get(m.jenis).urut) / A.ATURAN.length) * (m.jenis.startsWith("maks") ? 0 : 1); x[tetap.has(m.jenis) ? "t" : "l"] += b; }); return x; };
    let cepat = 0, harian = 0; const wMhs = acakTk.maksmhs, wDos = acakTk.maksdosen;
    [...K1.blok.keys()].forEach((k) => { const b = K1.blok.get(k), p = { h: pilih([1, 2, 5]), s: 1 + Math.floor(r() * (13 - b.lama)), r: null, a: null, k: false }; if (r() < 0.2) return; cepat += S1.biaya(k, p) - S0.biaya(k, p); S1.pasang(k, p); S0.pasang(k, p); });
    const per = new Map(); S1.pos.forEach((p, k) => { const b = K1.blok.get(k); [...b.grup.map((g) => "G" + g), ...b.dosen.map((d) => "D" + d)].forEach((g) => { const x = `${g}|${p.h}`; if (!per.has(x)) per.set(x, new Set()); per.get(x).add(b.kelas); }); });
    const w1 = (tk, id) => (tk ? DASAR[tk] * (1.4 - (0.4 * A.PETA_ATURAN.get(id).urut) / A.ATURAN.length) : 0); per.forEach((ks, g) => { harian += Math.max(0, ks.size - (g[0] === "G" ? ist.maks : ist.maks_dosen)) * (g[0] === "G" ? w1(wMhs, "maksmhs") : w1(wDos, "maksdosen")); });
    n++; if (Math.abs(cepat - nilai(K1).l - harian) > 0.01) { beda++; console.log("   beda", u, cepat.toFixed(2), (nilai(K1).l + harian).toFixed(2)); }
  }
  ok(!beda, `biaya cepat = JadwalAturan pada ${n} susunan acak dengan tingkat, batas, dan jeda acak`);
}

/* yang terkunci dan yang sudah ada */
const kunci = [...pos].slice(0, 12).map(([k, p]) => [k, { ...p, k: true }]), lepas = [...pos].slice(12, 40), awal = new Map([...kunci, ...lepas]);
h = jalan(S.kuliah(K, awal, CEPAT)); ok(h.letak.length === K.blok.size - 40 && !h.letak.some(([k]) => awal.has(k)) && !A.periksa(K, jadi(awal, h)).keras.length, "isi yang belum: 40 kotak yang sudah ada tidak tersentuh");
h = jalan(S.kuliah(K, awal, { ...CEPAT, ulang: true })); ok(h.letak.length === K.blok.size - 12 && !h.letak.some(([k]) => awal.has(k) && awal.get(k).k) && !A.periksa(K, jadi(kunci, h)).keras.length, "susun ulang: hanya 12 kotak terkunci yang tetap");
const [x, y] = [...K.blok.values()].filter((b) => b.m.ke === 3 && b.kel && b.kel[0] === "A" && b.jenis === "teori"), tabrak = new Map([[x.key, { h: 1, s: 1, r: "D:1.1", a: null, k: true }], [y.key, { h: 1, s: 1, r: "D:III.2", a: null, k: true }]]);
h = jalan(S.kuliah(K, tabrak, { ...CEPAT, ulang: true })); c = A.periksa(K, jadi(tabrak, h)); ok(c.keras.length === 1 && c.keras[0].jenis === "mahasiswa" && h.sisa.length === 0, "bentrok antara dua kotak terkunci dibiarkan, tidak menambah bentrok lain");

/* tingkat aturan dari "Aturan jadwal" diikuti */
K = buat({ aturan: { kosong: [{ hari: 1, mulai: "07:00", selesai: "18:05", ket: "uji" }, { hari: 2, mulai: "13:00", selesai: "18:05", ket: "uji" }], bracket: [], tingkat: { jamkosong: 3 } } }); h = jalan(S.kuliah(K, new Map(), CEPAT)); pos = new Map(h.letak);
ok(![...pos.values()].some((p) => p.h === 1 || (p.h === 2 && p.s > 6)) && !A.periksa(K, pos).keras.length, `jam kosong dijadikan wajib: Senin dan Selasa siang benar-benar kosong (${h.sisa.length} tidak mendapat tempat)`);

/* ruang briefing dan daftar kuliah di SGLC */
K = buat({ aturan: { briefing: ["1.1"], sglc: { semester: [], mk: ["Kalkulus", "Wajib 3.3"] } }, ubah: (D) => { D.ruang.push(R("III.1", 117)); } }); h = jalan(S.kuliah(K, new Map(), CEPAT)); pos = new Map(h.letak); c = A.periksa(K, pos);
ok(!h.sisa.length && !c.keras.length && !c.lunak.length, `1.1 disisihkan dan hanya dua MK di SGLC: semua tetap mendapat tempat (${c.lunak.length} perhatian, ${c.imbauan.length} imbauan)`);
ok([...pos].every(([k, p]) => { const b = K.blok.get(k); return b.jenis !== "teori" || (p.r !== "D:1.1" && (p.r === "L:s0") === ["Kalkulus", "Wajib 3.3"].includes(b.m.nama)); }), "tidak ada kuliah di 1.1; yang di SGLC persis yang terdaftar");
ok(B("Praktikum Survei Terestris I").every((p) => p.r === "L:lap" && p.a === "1.1") && B("Praktikum Fotogrametri").every((p) => p.a === null), "praktikum lapangan mendapat briefing di 1.1; praktikum laboratorium tidak");

/* tidak mungkin: satu dosen mengajar semuanya */
K = buat({ ubah: (D) => D.kelas.forEach((k) => { k.dosen = ["d0"]; }) }); h = jalan(S.kuliah(K, new Map(), CEPAT)); pos = new Map(h.letak); c = A.periksa(K, pos);
ok(h.sisa.length > 20 && !c.keras.length && pos.size >= 22, `satu dosen untuk semua kelas: ${pos.size} diletakkan, ${h.sisa.length} tetap di daftar, tanpa bentrok`);
K = buat({ aturan: { tingkat: { tanparuang: 3 } }, ubah: (D) => { D.kelas[14].kuota = 999; } }); h = jalan(S.kuliah(K, new Map(), CEPAT)); ok(h.sisa.length >= 1 && h.sisa.every((k) => K.blok.get(k).kuota === 999), "kelas yang tidak muat di ruang mana pun tetap di daftar");

/* ujian */
K = buat(); const U = A.unitUjian(K), at = { sesi: [["07:15", "09:15"], ["09:30", "11:30"], ["13:00", "15:00"], ["15:30", "17:30"]], maks: 2, isi: 100, sabtu: false, mulai: "2027-10-04", selesai: "2027-10-15", libur: new Set(["2027-10-06"]) }, kul = new Map(jalan(S.kuliah(K, new Map(), CEPAT)).letak);
const k0 = [...U.keys()][9], tetap = new Map([[k0, { t: "2027-10-05", i: 2, r: ["D:III.6"], k: true }]]); h = jalan(S.ujian(K, tetap, at, { ...CEPAT, ulang: true, letakKuliah: kul })); pos = jadi(tetap, h); c = A.periksaUjian(K, U, pos, at);
ok(pos.size === U.size && !h.sisa.length && !c.keras.length && !c.lunak.length, `ujian: ${pos.size} MK tersusun tanpa bentrok dan tanpa catatan`);
ok(pos.get(k0).r[0] === "D:III.6" && pos.get(k0).t === "2027-10-05" && ![...pos.values()].some((p) => p.t === "2027-10-06" || [0, 6].includes(new Date(p.t).getUTCDay())), "ujian terkunci tetap; hari libur dan akhir pekan tidak dipakai");
ok([...pos.values()].every((p) => p.r.length), "semua ujian mendapat ruang");
h = jalan(S.ujian(K, new Map(), { ...at, selesai: "2027-10-04", sesi: at.sesi.slice(0, 1) }, { ...CEPAT, letakKuliah: kul })); pos = new Map(h.letak); ok(h.sisa.length > 20 && !A.periksaUjian(K, U, pos, { ...at, selesai: "2027-10-04", sesi: at.sesi.slice(0, 1) }).keras.length, `hanya satu sesi ujian: ${pos.size} diletakkan, ${h.sisa.length} tetap di daftar, tanpa bentrok`);
console.log(`LULUS uji_jadwal_susun (${n})`);
