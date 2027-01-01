// Uji "Ambil dari semester lain" (pesanruang/js/jadwal-salin.js), bagian yang murni, tanpa database:
//   node supabase/tests/uji_jadwal_salin.js
"use strict";
const path = require("path"), assert = require("assert"), S = require(path.join(__dirname, "../../pesanruang/js/jadwal-salin.js"));
let n = 0; const ok = (b, teks) => { assert(b, "GAGAL: " + teks); n++; console.log("OK ", teks); };
const SLOT = [["07:15", "08:05"], ["08:05", "08:55"], ["09:00", "09:50"], ["09:50", "10:40"], ["10:40", "11:30"], ["11:30", "12:20"], ["13:00", "13:50"], ["13:50", "14:40"], ["14:40", "15:30"], ["15:35", "16:25"], ["16:25", "17:15"], ["17:15", "18:05"]].map(([mulai, selesai], i) => ({ no: i + 1, mulai, selesai }));
const mk = (id, mk_id, nama, o = {}) => ({ id, mk_id, nama, kode: mk_id, program: "S1", ke: 4, sifat: "W", sks: 2, sks_teori: 2, sks_praktikum: 0, ujian: true, ...o }), kelas = (id, m, label, o = {}) => ({ id, mk: m, jenis: "teori", label, kuota: 70, pola: [2], peserta: null, dosen: ["d1"], luar: null, judul: `4${label} ${m}`, ...o });
const ruang = [{ kode: "III.5", nama: "III.5", kapasitas: 80, kelompok: "kuliah" }, { kode: "III.6", nama: "III.6", kapasitas: 190, kelompok: "kuliah" }], luar = (id) => [{ id, nama: "SGLC (ruang menyusul)", gedung: "SGLC", kapasitas: null, jatah: [], bebas: true }], dosen = [{ id: "d1", kode: "CLV", nama: "Calvin" }, { id: "d2", kode: "HST", nama: "Heri" }];
const semester = (kode) => ({ kode, slot_tutup: [506], sabtu: false, aturan: {}, libur: [] });
// asal: Genap 2026/2027
const ASAL = { slot: SLOT, semester: semester("2026-2"), dosen: [...dosen, { id: "d9", kode: "XXX", nama: "Pensiun" }], ruang: [...ruang, { kode: "III.9", nama: "III.9", kapasitas: 50, kelompok: "kuliah" }], ruang_luar: luar("sA"),
  mk: [mk("a1", "M1", "Geologi", { sks: 3, sks_teori: 3 }), mk("a2", "M2", "Survei Deformasi & Geodinamika"), mk("a3", "L3", "Penginderaan Jauh Lama"), mk("a4", "M4", "Kadaster"), mk("a5", "L5", "Sudah Dihapus"), mk("a6", "M1", "Geologi", { program: "IUP", ujian: false }), mk("a7", "M7", "Belum Berkelas"), mk("a8", "M8", "Basis Data", { sks: 3, sks_teori: 2, sks_praktikum: 1 })],
  kelas: [kelas("a1A", "a1", "A", { pola: [2, 1] }), kelas("a1B", "a1", "B", { pola: [2, 1] }), kelas("a2A", "a2", "A"), kelas("a3A", "a3", "A"), kelas("a4A", "a4", "A"), kelas("a5A", "a5", "A"), kelas("a6I", "a6", "IUP", { kuota: 15 }), kelas("a7A", "a7", "A"), kelas("a8A", "a8", "A", { dosen: ["d1", "d9"], peserta: ["A"] }), kelas("a8P", "a8", "A", { jenis: "praktikum", pola: [3] })] };
const POS = new Map(Object.entries({ "a1A:1": { h: 1, s: 1, r: "D:III.5", a: null }, "a1A:2": { h: 3, s: 4, r: "D:III.9", a: null }, "a1B:1": { h: 2, s: 1, r: "L:sA", a: null }, "a1B:2": { h: 4, s: 4, r: null, a: null }, "a2A:1": { h: 2, s: 7, r: "D:III.6", a: null }, "a3A:1": { h: 3, s: 7, r: "D:III.6", a: null }, "a4A:1": { h: 4, s: 7, r: "D:III.6", a: null }, "a5A:1": { h: 5, s: 7, r: "D:III.6", a: null }, "a6I:1": { h: 5, s: 1, r: "D:III.5", a: null }, "a8A:1": { h: 1, s: 4, r: "D:III.5", a: null }, "a8P:1": { h: 1, s: 7, r: "D:III.5", a: "III.9" } }));
// kini: Genap 2027/2028, kurikulum sebagian berganti
const KINI = { slot: SLOT, semester: semester("2027-2"), dosen, ruang, ruang_luar: luar("sB"),
  mk: [mk("b1", "M1", "Geologi", { sks: 3, sks_teori: 3 }), mk("b2", "N2", "Survei Deformasi dan Geodinamika"), mk("b3", "N3", "Pengindraan Jauh Dasar"), mk("b4", "M4", "Kadaster", { sks: 3, sks_teori: 3 }), mk("b6", "M1", "Geologi", { program: "IUP" }), mk("b7", "M7", "Belum Berkelas"), mk("b9", "N9", "Mata Kuliah Baru")],
  kelas: [kelas("b1A", "b1", "A", { pola: [2, 1] }), kelas("b1B", "b1", "B", { pola: [2, 1] }), kelas("b1C", "b1", "C", { pola: [2, 1] }), kelas("b2A", "b2", "A"), kelas("b3A", "b3", "A"), kelas("b4A", "b4", "A", { pola: [3] }), kelas("b6I", "b6", "IUP", { kuota: 15 }), kelas("b7A", "b7", "A"), kelas("b9A", "b9", "A")] };
const setara = S.petaSetara([["N3", "L3"]]);

const p = S.pasangkanMk(ASAL.mk, KINI.mk, setara), t = (id) => (p.get(id) ? `${p.get(id).mk.id}:${p.get(id).cara}` : "-");
ok([..."1234567"].map((i) => t("a" + i)).join(" ") === "b1:sama b2:nama b3:setara b4:sama - b6:sama b7:sama", "MK dipasangkan: MK yang sama, setara antarkurikulum, lalu nama (& = dan); S1 dan IUP tidak tertukar");
const h = S.salinKuliah(ASAL, KINI, setara, POS), l = (k) => { const x = h.letak.get(k); return x ? [x.h, x.s, x.r].join("/") : "-"; };
ok(l("b1A:1") === "1/1/D:III.5" && l("b1B:1") === "2/1/L:sB" && l("b2A:1") === "2/7/D:III.6" && l("b3A:1") === "3/7/D:III.6" && l("b6I:1") === "5/1/D:III.5", "hari, jam, dan ruang ikut; ruang SGLC dicocokkan menurut namanya");
ok(l("b1A:2") === "3/4/" && h.tanpaRuang.length === 1 && l("b1B:2") === "4/4/", "ruang yang sudah tidak ada: jamnya tetap dipakai, ruangnya dikosongkan dan disebut");
const b = Object.fromEntries(h.belum.map((x) => [x.judul, `${x.n} ${x.sebab}`]));
ok(b["4C b1"] === "2 kelas baru" && b["4A b4"] === "1 lama pertemuannya berubah" && b["4A b9"] === "1 tidak ada di semester asal" && b["4A b7"] === "1 di semester asal belum dijadwalkan" && h.letak.size + h.belum.reduce((x, y) => x + y.n, 0) === h.jumlah, "yang perlu diatur sendiri beserta alasannya; jumlahnya pas");
ok(h.lepas.join() === "Sudah Dihapus,Basis Data" && h.cara.sama === 4 && h.cara.setara === 1 && h.cara.nama === 1 && [...h.letak.values()].every((x) => x.k === false), "MK asal yang tidak dipakai disebut; letak salinan tidak terkunci");

const katalog = [{ id: "M8", nama: "Basis Data", jenjang: "S1", tahun: 2026, sks: 3, praktikum: 1, ke: 4, sifat: "W" }, { id: "M1", nama: "Geologi", jenjang: "S1", tahun: 2026, sks: 3, praktikum: 0, ke: 4, sifat: "W" }], r = S.rencanaTambah(ASAL, KINI, setara, katalog);
ok(r.rows.length === 1 && r.rows[0].mk_id === "M8" && r.rows[0].teori === 2 && r.rows[0].praktikum === 1 && r.rows[0].kelas.length === 2 && r.rows[0].kelas[0].dosen.join() === "d1" && r.rows[0].kelas[0].peserta.join() === "A" && r.rows[0].kelas[1].pola.join() === "3", "MK yang belum ada ditambahkan beserta kelas, pertemuan, dan dosen yang masih aktif");
ok(r.tanpa.map((x) => x.nama).join() === "Sudah Dihapus", "MK yang tidak ada lagi di SIPORTO dilaporkan");
const h2 = S.salinKuliah(ASAL, S.andaikan(KINI, r.rows), setara, POS); ok(h2.letak.size === h.letak.size + 2 && h2.jumlah === h.jumlah + 2 && h2.letak.get("+S1|M8|praktikum|A:1").a === null, "ringkasan sebelum dikirim ikut menghitung MK yang akan ditambahkan");
const k2 = [{ id: "B8", nama: "Basis Data Geospasial", jenjang: "S1", tahun: 2026, sks: 4, praktikum: 1, ke: 6, sifat: "PW" }], r2 = S.rencanaTambah(ASAL, KINI, S.petaSetara([["N3", "L3"], ["B8", "M8"]]), k2).rows[0];
ok(r2.mk_id === "B8" && r2.teori === 3 && r2.ke === 6 && r2.sifat === "PW" && !r2.kelas[0].pola && r2.kelas[1].pola.join() === "3", "kurikulum berbeda: SKS, semester, dan sifat mengikuti yang baru; pembagian pertemuan yang SKS-nya berubah memakai bawaan");
const r3 = S.rencanaTambah(ASAL, { ...KINI, mk: [], kelas: [] }, setara, [...katalog, { ...katalog[1], id: "M7", nama: "Belum Berkelas", sks: null }]); ok(r3.rows.map((x) => `${x.program}${x.mk_id}`).join() === "S1M1,IUPM1,S1M8" && r3.rows[1].ujian === false && r3.tanpa.some((x) => /SKS/.test(x.sebab)), "semester masih kosong: semua MK yang ada di SIPORTO dibawa, tanda tidak diujikan ikut");

/* ujian: hari ujian ke-n */
const at = (mulai, selesai, libur = []) => ({ sesi: [["07:15", "09:15"], ["09:30", "11:30"]], maks: 2, isi: 100, sabtu: false, mulai, selesai, libur: new Set(libur) }), A1 = at("2027-03-29", "2027-04-09", ["2027-03-30"]), A2 = at("2028-03-27", "2028-04-07", ["2028-03-27"]);
const UJI = new Map(Object.entries({ a1: { t: "2027-03-29", i: 1, r: ["D:III.6"] }, a2: { t: "2027-03-31", i: 2, r: ["D:III.5", "D:III.9"] }, a3: { t: "2027-04-09", i: 1, r: ["L:sA"] }, a4: { t: "2027-04-03", i: 1, r: [] } })), u = S.salinUjian(ASAL, KINI, setara, UJI, A1, A2), x = (k) => { const z = u.letak.get(k); return z ? `${z.t}/${z.i}/${z.r}` : "-"; };
ok(x("b1") === "2028-03-28/1/D:III.6" && x("b2") === "2028-03-29/2/D:III.5" && x("b3") === "2028-04-07/1/L:sB", "ujian hari ke-n menjadi hari ke-n; libur kedua semester dilewati; sesi dan ruang tetap");
ok(u.belum.some((z) => z.judul === "Kadaster" && /hari ujiannya/.test(z.sebab)) && u.belum.some((z) => z.judul === "Mata Kuliah Baru") && u.letak.size + u.belum.length === u.jumlah, "ujian yang harinya tidak ada padanannya atau MK baru: diatur sendiri");
console.log(`LULUS uji_jadwal_salin (${n})`);
