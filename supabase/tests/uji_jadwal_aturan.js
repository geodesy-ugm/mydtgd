// Uji mesin aturan Simulasi Jadwal (pesanruang/js/jadwal-aturan.js).
//   node supabase/tests/uji_jadwal_aturan.js            bagian A saja (tanpa database)
//   node supabase/tests/uji_jadwal_aturan.js t 2026-2   + bagian B: jadwal DAN aturan acak dibandingkan dengan private.jd_periksa & jd_periksa_ujian
// Tanda pada hasil: "!" wajib (bentrok), tanpa tanda = diutamakan, "~" imbauan.
//   (DB "t" dari: bash supabase/tests/db_jadwal.sh)
"use strict";
const { execFileSync } = require("child_process"), path = require("path"), assert = require("assert");
const A = require(path.join(__dirname, "../../pesanruang/js/jadwal-aturan.js"));
let n = 0; const ok = (b, teks) => { assert(b, "GAGAL: " + teks); n++; console.log("OK ", teks); };
let benih = 20270101; const acak = () => ((benih = (benih * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff), pilih = (xs) => xs[Math.floor(acak() * xs.length)];

/* ------------------------------------------------------------------ A. data kecil buatan */
const SLOT = [["07:15", "08:05"], ["08:05", "08:55"], ["09:00", "09:50"], ["09:50", "10:40"], ["10:40", "11:30"], ["11:30", "12:20"], ["13:00", "13:50"], ["13:50", "14:40"], ["14:40", "15:30"], ["15:35", "16:25"], ["16:25", "17:15"], ["17:15", "18:05"]].map(([mulai, selesai], i) => ({ no: i + 1, mulai, selesai }));
const mk = (id, program, ke, sifat = "W", o = {}) => ({ id, program, ke, sifat, nama: id, kode: id, kurikulum: "S1-2026", sks: 2, sks_teori: 2, sks_praktikum: 0, ujian: true, ...o });
const kelas = (id, m, label, o = {}) => ({ id, mk: m, jenis: "teori", label, kuota: 70, pola: [2], peserta: null, dosen: [], luar: null, judul: id, ...o });
const TANPA = { maksmhs: 0, jedamhs: 0, maksdosen: 0, jedadosen: 0, sglc: 1 }, SGLC = { briefing: [], sglc: { semester: [1, 2], mk: [] } };   // aturan istirahat dan ruang dimatikan di bagian lama, diuji sendiri di bawah
const D = {
  slot: SLOT, semester: { kode: "2026-2", aturan: { ...SGLC, tingkat: TANPA }, slot_tutup: [506], bawaan: { S1W: [2, 70], S1P: [1, 70], IUP: [1, 15], S2: [1, 40], MBR: [1, 15], S3: [1, 15] } },
  mk: [mk("SIG", "S1", 4), mk("FOTO", "S1", 4), mk("PRAK", "S1", 4, "W", { sks_teori: 0, sks_praktikum: 1, ujian: false }), mk("TUNGGAL", "S1", 4), mk("P1", "S1", 6, "PW"), mk("P2", "S1", 6, "P"), mk("U1", "S1", 6, "U"), mk("U2", "S1", 6, "U"), mk("SIGIUP", "IUP", 4), mk("SATU", "S1", 2), mk("S2A", "S2", null, "W")],
  kelas: [kelas("sigA", "SIG", "A", { dosen: ["clv", "hst"] }), kelas("sigB", "SIG", "B", { dosen: ["clv", "hst"] }), kelas("fotoA", "FOTO", "A", { dosen: ["hrt"] }), kelas("fotoB", "FOTO", "B", { dosen: ["hrt"] }),
    kelas("prakA", "PRAK", "A", { jenis: "praktikum", pola: [3] }), kelas("prakB", "PRAK", "B", { jenis: "praktikum", pola: [3] }), kelas("prakC", "PRAK", "C", { jenis: "praktikum", pola: [3], kuota: 20 }), kelas("tunggalA", "TUNGGAL", "A"),
    kelas("p1", "P1", "A"), kelas("p2", "P2", "A"), kelas("u1", "U1", "A"), kelas("u2", "U2", "A"), kelas("iup", "SIGIUP", "IUP", { kuota: 15, dosen: ["tad"] }), kelas("satuA", "SATU", "A", { pola: [2, 1] }), kelas("s2", "S2A", "A", { kuota: 40, dosen: ["clv"] })],
  dosen: [{ id: "clv", kode: "CLV", nama: "Calvin" }, { id: "hst", kode: "HST", nama: "Heri" }, { id: "hrt", kode: "HRT", nama: "Harin" }, { id: "tad", kode: "TAD", nama: "Trias" }],
  ruang: [{ kode: "III.6", nama: "III.6", kapasitas: 190, kelompok: "kuliah" }, { kode: "III.5", nama: "III.5", kapasitas: 80, kelompok: "kuliah" }, { kode: "III.7", nama: "III.7", kapasitas: 12, kelompok: "kuliah" }, { kode: "LAB", nama: "LAB", kapasitas: 16, kelompok: "lab" }, { kode: "Lainnya", nama: "Lainnya", kapasitas: null, kelompok: "lainnya", bebas: true }],
  ruang_luar: [{ id: "s1", nama: "4B2", gedung: "SGLC", kapasitas: 100, jatah: [11], bebas: false }, { id: "s0", nama: "SGLC (ruang menyusul)", gedung: "SGLC", kapasitas: null, jatah: [], bebas: true }],
};
const K = A.siapkan(D), P = (o) => new Map(Object.entries(o).map(([k, [h, s, r, a]]) => [k, { h, s, r: r || null, a: a || null }]));
const tanda = (x) => [...x.keras.map((m) => m.jenis + "!"), ...x.lunak.map((m) => m.jenis), ...x.imbauan.map((m) => m.jenis + "~")].sort().join();
const jenis = (o, izin, k = K) => tanda(A.periksa(k, P(o), izin));
ok(K.blok.size === 16 && K.blok.get("satuA:2").lama === 1, "blok: satu per pertemuan, pola 2 + 1 menjadi dua blok");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "sigB:1": [1, 1, "D:III.5"] }) === "dosen!", "SIG A dan B bersamaan: hanya dosen yang bentrok");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "sigB:1": [1, 3, "D:III.6"] }) === "", "berurutan di ruang yang sama: tidak bentrok");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "fotoA:1": [1, 2, "D:III.5"] }) === "mahasiswa!", "4A di dua MK beririsan satu slot: mahasiswa bentrok");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "fotoB:1": [1, 1, "D:III.5"] }) === "", "4A dan 4B di MK berbeda: boleh");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "tunggalA:1": [1, 1, "D:III.5"] }) === "mahasiswa!", "MK satu kelas diikuti semua: bentrok dengan 4A");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "iup:1": [1, 1, "D:III.5"] }) === "", "IUP terpisah dari reguler");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "s2:1": [1, 1, "D:III.5"] }) === "dosen!", "dosen yang sama di S1 dan S2: bentrok");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "prakC:1": [1, 1, "D:LAB"] }) === "kapasitasprak,mahasiswa!", "praktikum kelas C campuran: bentrok dengan 4A; kapasitas lab hanya perhatian");
ok(jenis({ "prakA:1": [1, 1, "D:LAB"], "prakC:1": [1, 4, "D:LAB"] }) === "kapasitasprak,kapasitasprak", "praktikum A lalu C berurutan: aman");
ok(jenis({ "p1:1": [2, 1, "D:III.6"], "p2:1": [2, 1, "D:III.5"] }) === "pilihan", "dua MK pilihan seangkatan: perhatian");
ok(jenis({ "u1:1": [2, 1, "D:III.6"], "u2:1": [2, 1, "D:III.5"] }) === "pilihan" && jenis({ "u1:1": [2, 1, "D:III.6"], "p2:1": [2, 1, "D:III.5"] }) === "pilihanwajib!", "sesama MK universitas: perhatian; universitas lawan pilihan: bentrok pilihan & wajib");
ok(jenis({ "sigA:1": [5, 5, "D:III.6"] }) === "jam!" && jenis({ "sigA:1": [1, 6, "D:III.6"] }) === "jam!" && jenis({ "sigA:1": [1, 12, "D:III.6"] }) === "jam!", "salat Jumat, jeda siang, dan lewat jam terakhir");
ok(jenis({ "sigA:1": [1, 1, "D:III.7"] }) === "kapasitas!" && jenis({ "sigA:1": [1, 1, "D:LAB"] }) === "jenisruang~,kapasitas!", "kapasitas teori bentrok; teori di laboratorium imbauan");
ok(jenis({ "satuA:1": [1, 1, "L:s1"] }) === "" && jenis({ "satuA:1": [1, 4, "L:s1"] }) === "jatah!" && jenis({ "satuA:1": [1, 1, "D:III.6"] }) === "sglc~", "ruang SGLC: jatah sesi, tahun pertama di departemen hanya imbauan");
ok(jenis({ "satuA:1": [1, 1, "L:s0"], "iup:1": [1, 1, "L:s0"] }) === "", "ruang menyusul boleh dipakai bersamaan");
ok(jenis({ "prakA:1": [1, 1, "D:LAB", "III.5"], "iup:1": [1, 1, "D:III.5"] }) === "kapasitasprak,ruang!" && jenis({ "prakA:1": [1, 1, "D:LAB", "III.5"], "iup:1": [1, 2, "D:III.5"] }) === "kapasitasprak", "ruang pengarahan hanya terpakai di slot pertama");
const bentrok = A.periksa(K, P({ "sigA:1": [1, 1, "D:III.6"], "sigB:1": [1, 1, "D:III.5"] })).keras[0];
ok(bentrok.kunci === "dosen|sigA:1|sigB:1" && /CLV, HST/.test(bentrok.teks), "kunci masalah tetap dan teks menyebut dosennya");
ok(jenis({ "sigA:1": [1, 1, "D:III.6"], "sigB:1": [1, 1, "D:III.5"] }, new Set([bentrok.kunci])) === "", "bentrok yang dibolehkan tidak dihitung");
ok(A.namaRuang(K, "L:s1") === "SGLC 4B2" && A.namaRuang(K, "L:s0") === "SGLC (ruang menyusul)" && A.rentangJam(K, 1, 3) === "07.15–09.50", "nama ruang luar & rentang jam");

/* ------------------------------------------------------------------ A2. aturan dari chat Sekprodi 1 Jan 2027 */
const ATUR = { bracket: [{ mk: "KALKULUS", hari: [2, 4], sesi: 1, mulai: "07:00" }, { mk: "humaniora digital ", hari: [5], sesi: 2, mulai: null }], iup: false,
  kosong: [{ hari: 5, mulai: "09:00", selesai: "11:00", ket: "RKD" }], ruang: { "III.7": ["S2", "MBR", "S3", "IUP"] } };
const D2 = { ...D, semester: { ...D.semester, aturan: { ...SGLC, ...ATUR, tingkat: TANPA } },
  mk: [...D.mk, mk("Kalkulus", "S1", 1, "W", { sks: 3, sks_teori: 3 }), mk("Humaniora Digital", "S1", 1), mk("Geologi", "S1", 1), mk("Kalkulus ", "IUP", 1), mk("LAIN", "S1", 3), mk("W8", "S1", 8), mk("P8", "S1", 8, "P")],
  kelas: [...D.kelas, kelas("kalA", "Kalkulus", "A", { pola: [3] }), kelas("kalB", "Kalkulus", "B", { pola: [3] }), kelas("hum", "Humaniora Digital", "A"), kelas("geo", "Geologi", "A"), kelas("kalIup", "Kalkulus ", "IUP", { kuota: 15 }), kelas("lain", "LAIN", "A"), kelas("w8", "W8", "A"), kelas("p8", "P8", "A", { kuota: 12 })] };
const K2 = A.siapkan(D2), j2 = (o, k = K2) => jenis(o, undefined, k), setel = (x) => A.siapkan({ ...D2, semester: { ...D2.semester, aturan: { ...SGLC, ...ATUR, ...x, tingkat: { ...TANPA, ...(x.tingkat || {}) } } } }), S0 = "L:s0";
ok(j2({ "kalA:1": [2, 1, S0] }) === "" && j2({ "kalA:1": [4, 1, S0] }) === "" && j2({ "kalA:1": [1, 1, S0] }) === "bracket!" && j2({ "kalA:1": [2, 4, S0] }) === "bracket!" && j2({ "kalA:1": [2, 2, S0] }) === "bracket!", "jadwal pasti FT: Kalkulus hanya Selasa/Kamis dan utuh di sesi 1 (nama tidak peka huruf besar dan spasi)");
ok(j2({ "hum:1": [5, 4, S0] }) === "" && j2({ "hum:1": [5, 1, S0] }) === "bracket!" && j2({ "hum:1": [5, 5, S0] }) === "jam!", "Humaniora Digital Jumat sesi 2: boleh walau jam itu dianjurkan kosong; slot salat Jumat tetap tertutup");
ok(j2({ "kalIup:1": [1, 7, S0] }) === "" && j2({ "kalIup:1": [1, 7, S0] }, setel({ iup: true })) === "bracket!", "IUP tidak ikut jadwal FT kecuali dinyalakan");
ok(j2({ "geo:1": [2, 1, S0] }) === "jambracket" && j2({ "geo:1": [2, 4, S0] }) === "" && j2({ "geo:1": [1, 1, S0] }) === "" && j2({ "lain:1": [2, 1, "D:III.6"] }) === "", "jam MK FT dijaga untuk angkatan yang mengambilnya saja");
const tiga = (k, p) => A.waktuBlok(K2, K2.blok.get(k), p).join("-");
ok(tiga("kalA:1", { h: 2, s: 1 }) === "07:00-09:30" && tiga("kalA:1", { h: 1, s: 1 }) === "07:15-09:50" && tiga("geo:1", { h: 2, s: 1 }) === "07:15-08:55" && tiga("hum:1", { h: 5, s: 4 }) === "09:50-11:30", "jam MK FT 07.00-09.30; di luar jadwal pasti atau tanpa jam fakultas memakai jam slot");
ok(A.teksBracket(ATUR.bracket[0]) === "Selasa atau Kamis sesi 1 (07.00–09.30)" && A.teksBracket(ATUR.bracket[1]) === "Jumat sesi 2", "teks jadwal pasti");
ok(j2({ "sigA:1": [5, 3, "D:III.6"] }) === "jamkosong~" && j2({ "sigA:1": [5, 2, "D:III.6"] }) === "jamkosong~" && j2({ "sigA:1": [5, 1, "D:III.6"] }) === "" && j2({ "sigA:1": [4, 3, "D:III.6"] }) === "", "Jumat 09.00-11.00: imbauan saja, slot 1-2 (sampai 08.55) bebas");
ok(j2({ "p8:1": [1, 1, "D:III.7"] }) === "ruangprioritas~" && j2({ "iup:1": [1, 1, "D:III.7"] }) === "kapasitas!" && /diprioritaskan untuk S2, S3, dan IUP/.test(A.periksa(K2, P({ "p8:1": [1, 1, "D:III.7"] })).imbauan[0].teks), "ruang prioritas: imbauan bagi program lain");
// mengulang: satu-satunya kelas SATU (semester 2) bersamaan dengan kuliah wajib 4A
ok(j2({ "satuA:1": [1, 1, S0], "sigA:1": [1, 2, "D:III.6"] }) === "ulang" && /^Mahasiswa 4A tidak bisa mengulang SATU: bersamaan dengan sigA \(Senin 08\.05–09\.50\)\.$/.test(A.periksa(K2, P({ "satuA:1": [1, 1, S0], "sigA:1": [1, 2, "D:III.6"] })).lunak[0].teks), "MK semester 2 bersamaan dengan wajib 4A: 4A tidak bisa mengulang");
ok(j2({ "satuA:1": [1, 1, S0], "satuA:2": [2, 1, S0], "sigA:1": [2, 1, "D:III.6"], "sigB:1": [1, 1, "D:III.5"] }) === "ulang,ulang", "satu pertemuan saja yang bersamaan sudah menutup kelas itu, dihitung per kelompok (4A dan 4B)");
ok(j2({ "sigA:1": [1, 1, "D:III.6"], "u1:1": [1, 1, "D:III.5"] }) === "", "dua kelas dan baru satu yang bersamaan (kelas B belum dijadwalkan): masih bisa diulang");
ok(j2({ "sigA:1": [1, 1, "D:III.6"], "sigB:1": [1, 3, "D:III.6"], "u1:1": [1, 2, "D:III.5"] }) === "ulang", "kedua kelas SIG bersamaan dengan wajib semester 6: tidak bisa diulang");
ok(j2({ "p1:1": [1, 1, "D:III.6"], "w8:1": [1, 1, "D:III.5"] }) === "lintas" && j2({ "p8:1": [1, 1, "D:LAB"], "u1:1": [1, 1, "D:III.5"] }) === "jenisruang~,lintas" && j2({ "p1:1": [1, 1, "D:III.6"], "sigA:1": [1, 1, "D:III.5"] }) === "", "MK pilihan lintas semester 6 dan 8 (dua arah); mahasiswa semester 4 tidak dihitung");
ok(j2({ "p1:1": [2, 1, "D:III.6"], "u1:1": [2, 1, "D:III.5"] }) === "pilihanwajib!" && /MK pilihan p1 .* karena bersamaan dengan MK wajib u1/.test(A.periksa(K2, P({ "p1:1": [2, 1, "D:III.6"], "u1:1": [2, 1, "D:III.5"] })).keras[0].teks), "MK pilihan lawan wajib seangkatan: bentrok tersendiri");
const dua = { "satuA:1": [1, 1, S0], "sigA:1": [1, 2, "D:III.6"], "lain:1": [5, 3, "D:III.6"], "kalA:1": [1, 7, S0] };
ok(j2(dua) === "bracket!,jamkosong~,ulang" && j2(dua, setel({ tingkat: { ulang: 3, jamkosong: 0, bracket: 1, dosen: 0 } })) === "bracket~,ulang!", "tingkat aturan: dinaikkan, diturunkan, dan dimatikan");
ok(j2({ "sigA:1": [1, 1, "D:III.6"], "sigB:1": [1, 1, "D:III.5"] }, setel({ tingkat: { dosen: 0, mahasiswa: 0, ruang: 0, jam: 0 } })) === "dosen!", "dosen, mahasiswa, ruang, dan jam tidak bisa diturunkan");
const urut = A.periksa(setel({ tingkat: { ulang: 3 } }), P({ ...dua, "sigB:1": [1, 2, "D:III.6"] })).keras.map((m) => m.jenis).join();
ok(urut === "dosen,ruang,bracket,ulang,ulang", `daftar masalah urut menurut prioritas (${urut})`);
const jl = A.daftarJalur(K2, P({ "sigA:1": [1, 1, "D:III.6"], "sigB:1": [1, 4, "D:III.6"], "u1:1": [1, 2, "D:III.5"], "p1:1": [1, 2, "D:III.1"] })), baca = (m, kolom) => jl.find((j) => j.m.id === m && j.kolom === kolom);
ok(baca("SIG", "6").hasil.map((x) => `${x.label}${x.bisa ? 1 : 0}`).join() === "A0,B1" && baca("P1", "6").aturan === null && !baca("P1", "6").hasil[0].bisa && baca("FOTO", "6").hasil.every((x) => x.bisa && x.belum) && !baca("SIG", "4A") && baca("SATU", "4B") && baca("P1", "8"), "tabel mengulang: kelas yang bisa diambil tiap kelompok, termasuk MK pilihan untuk angkatannya sendiri");
// sifat umum: menaruh satu blok memberi tambahan masalah yang sama dengan memeriksa ulang semuanya, apa pun aturannya
const DASAR_ATURAN = A.ATURAN.filter((a) => !a.tetap).map((a) => a.id);
const aturAcak = (mks, kodeRuang) => ({ briefing: kodeRuang.filter(() => acak() < 0.2), sglc: { semester: [1, 2, 4, 6].filter(() => acak() < 0.4), mk: mks.filter(() => acak() < 0.25).map((m) => (acak() < 0.3 ? ` ${m.toUpperCase()} ` : m)) }, istirahat: { maks: pilih([1, 2, 3]), maks_dosen: pilih([1, 2, 3]), jeda: pilih([0, 5, 20, 40, 50, 60, 100]) }, iup: acak() < 0.4, tingkat: Object.fromEntries(DASAR_ATURAN.map((id) => [id, acak() < 0.15 ? 0 : 1 + Math.floor(acak() * 3)])),
  bracket: [...new Set(Array.from({ length: Math.floor(acak() * 5) }, () => pilih(mks)))].map((m) => ({ mk: m, hari: [...new Set([pilih([1, 2, 3, 5]), pilih([1, 2, 5, 6])])].sort(), sesi: pilih([1, 2, 3, 4]), mulai: acak() < 0.5 ? null : undefined })).map((b) => ({ ...b, mulai: b.mulai === null ? null : ["07:00", "09:45", "13:10", "15:30"][b.sesi - 1] })),
  kosong: Array.from({ length: Math.floor(acak() * 3) }, () => pilih([{ hari: 5, mulai: "09:00", selesai: "11:00", ket: "" }, { hari: 1, mulai: "10:00", selesai: "11:00", ket: "x" }, { hari: 2, mulai: "12:10", selesai: "13:30", ket: "" }])),
  ruang: Object.fromEntries(kodeRuang.filter(() => acak() < 0.3).map((r) => [r, A.PROGRAM.filter(() => acak() < 0.5)])) });
const semuaKunci = (x) => [...x.keras, ...x.lunak, ...x.imbauan].map((m) => `${m.kunci}#${m.tk}`);
for (let u = 0; u < 400; u++) {
  const k = A.siapkan({ ...D2, semester: { ...D2.semester, aturan: aturAcak(D2.mk.map((m) => m.nama), D2.ruang.map((r) => r.kode)) } });
  const pos = new Map(); k.blok.forEach((b) => { if (acak() < 0.7) pos.set(b.key, { h: pilih([1, 2, 5]), s: 1 + Math.floor(acak() * (13 - b.lama)), r: pilih([...k.ruang.keys(), null]), a: b.jenis === "praktikum" ? pilih(["III.5", null]) : null }); });
  const kk = pilih([...pos.keys()]), p = pos.get(kk), tanpa = new Map(pos); tanpa.delete(kk);
  const b = new Set(semuaKunci(A.periksa(k, tanpa))), tambah = semuaKunci(A.periksa(k, pos)).filter((x) => !b.has(x)).sort();
  assert.deepStrictEqual(semuaKunci(A.cekTaruh(k, tanpa, kk, p)).filter((x) => !(x.startsWith("maks") && b.has(x))).sort(), tambah, `cekTaruh berbeda dengan periksa (putaran ${u})`);
}
ok(true, "400 jadwal dan aturan acak: cekTaruh = selisih periksa sebelum dan sesudah");

/* istirahat: batas kelas per hari dan jeda */
const KI = (x = {}) => A.siapkan({ ...D, semester: { ...D.semester, aturan: x } }), ji = (o, x) => { const k = KI(x); return jenis(o, undefined, k); }, isti = (o, x) => A.periksa(KI(x), P(o)), R6 = "D:III.6", R5 = "D:III.5";
ok(ji({ "sigA:1": [1, 1, R6], "fotoA:1": [1, 3, R5] }) === "jedamhs" && ji({ "sigA:1": [1, 1, R6], "fotoA:1": [1, 4, R5] }) === "", "dua kelas 4A bersambung: tanpa jeda; satu slot kosong di antaranya sudah cukup");
ok(ji({ "sigA:1": [1, 5, R6], "fotoA:1": [1, 7, R5] }) === "" && ji({ "sigA:1": [1, 5, R6], "fotoA:1": [1, 7, R5] }, { istirahat: { jeda: 50 } }) === "jedamhs", "istirahat siang 40 menit dihitung jeda, kecuali jedanya diminta 50 menit");
ok(ji({ "sigA:1": [1, 1, R6], "fotoB:1": [1, 3, R5] }) === "" && ji({ "sigA:1": [1, 1, R6], "p1:1": [1, 3, R5] }) === "", "beda kelas atau beda semester tidak perlu jeda");
ok(ji({ "satuA:1": [1, 1, S0], "satuA:2": [1, 3, S0] }) === "" && ji({ "sigA:1": [1, 1, R6], "sigB:1": [1, 3, R5] }) === "jedadosen~", "dua pertemuan kelas yang sama boleh bersambung; dosen yang mengajar 4A lalu 4B tanpa jeda: imbauan");
const empat = { "sigA:1": [1, 1, R6], "fotoA:1": [1, 4, R5], "tunggalA:1": [1, 7, R6], "prakA:1": [1, 10, "L:s0"] }, h4 = isti(empat).lunak.filter((m) => m.jenis === "maksmhs");
ok(h4.length === 1 && h4[0].blok.length === 4 && h4[0].kunci === "maksmhs|S1|4|1" && /Mahasiswa 4A punya 4 kelas hari Senin \(batas 3\)/.test(h4[0].teks), `empat kelas 4A sehari: satu catatan untuk keempat kotak (${h4[0].teks.slice(0, 60)}…)`);
ok(!isti(empat, { istirahat: { maks: 4 } }).lunak.some((m) => m.jenis === "maksmhs") && isti(empat, { tingkat: { maksmhs: 3 } }).keras.some((m) => m.jenis === "maksmhs"), "batasnya bisa diubah, tingkatnya bisa dinaikkan menjadi wajib");
ok(ji({ "sigA:1": [1, 1, R6], "sigB:1": [1, 4, R5], "s2:1": [1, 7, R6] }, { istirahat: { maks_dosen: 2 }, tingkat: { jenisruang: 0 } }) === "maksdosen~", "dosen: tiga kelas sehari padahal batasnya dua");
ok(A.cekTaruh(KI(), P(empat), "fotoB:1", { h: 1, s: 11, r: R5 }).lunak.length === 0 && A.cekTaruh(KI(), P({ "sigA:1": [1, 1, R6] }), "fotoA:1", { h: 1, s: 3, r: R5 }).lunak.some((m) => m.jenis === "jedamhs"), "saat kotak digeser: sel yang membuat tanpa jeda langsung ditandai");

/* ruang briefing praktikum dan kuliah di SGLC (MK di data kecil: SATU semester 2, SIG dan FOTO semester 4, LAIN semester 3) */
const KU = (x = {}) => A.siapkan({ ...D2, semester: { ...D2.semester, aturan: { ...ATUR, briefing: ["III.5"], sglc: { semester: [1], mk: [" foto", "Belum Ada"] }, ...x, tingkat: { maksmhs: 0, jedamhs: 0, maksdosen: 0, jedadosen: 0, jenisruang: 0, ...(x.tingkat || {}) } } } }), ju = (o, x) => jenis(o, undefined, KU(x));
ok(ju({ "sigA:1": [1, 1, R5] }) === "ruangbriefing" && ju({ "sigA:1": [1, 1, R6] }) === "" && ju({ "prakA:1": [1, 1, "L:s0", "III.5"] }) === "", "kuliah di ruang briefing: diutamakan pindah; briefing praktikumnya sendiri tidak dipersoalkan");
ok(ju({ "satuA:1": [1, 1, R6] }) === "" && ju({ "satuA:1": [1, 1, S0] }) === "sglc" && ju({ "satuA:1": [1, 1, S0] }, { sglc: { semester: [1, 2], mk: [] } }) === "", "semester 2 kuliah di departemen: di SGLC ditandai, kecuali semesternya dicentang");
ok(ju({ "fotoA:1": [1, 1, R6] }) === "sglc" && ju({ "fotoA:1": [1, 1, S0] }) === "" && ju({ "iup:1": [1, 1, S0] }) === "", "MK yang disebut namanya (huruf besar dan spasi diabaikan) di SGLC; hanya berlaku untuk S1");
ok(/FOTO kuliahnya di SGLC, bukan di III\.6/.test(A.periksa(KU(), P({ "fotoA:1": [1, 1, R6] })).lunak[0].teks) && A.keLapangan({ jenis: "praktikum", judul: "2A Praktikum Survei Terestris II" }) && !A.keLapangan({ jenis: "teori", judul: "2A Survei Terestris II" }), "pesannya menyebut tempat yang seharusnya; praktikum lapangan dikenali dari namanya");

/* ujian */
const unit = A.unitUjian(K), at = { sesi: [["07:15", "09:15"], ["09:30", "11:30"]], maks: 2, isi: 100, mulai: "2027-03-29", selesai: "2027-04-09", libur: new Set(["2027-04-01"]), sabtu: false };
const PU = (o) => new Map(Object.entries(o).map(([m, [t, i, r]]) => [m, { t, i, r }]));
const uji = (o, x = at, k = K, un = unit) => tanda(A.periksaUjian(k, un, PU(o), x));
ok(unit.size === 10 && !unit.has("PRAK") && unit.get("SIG").kuota === 140 && unit.get("SIG").dosen.length === 2, "unit ujian: satu per MK berteori, kuota semua kelas dijumlah");
ok(uji({ SIG: ["2027-03-29", 1, ["D:III.6"]], FOTO: ["2027-03-29", 1, ["D:III.5", "D:III.7"]] }) === "kapasitas!,mahasiswa!", "satu angkatan dua ujian di sesi yang sama; kapasitas gabungan kurang");
ok(uji({ SIG: ["2027-03-29", 1, ["D:III.6"]], P1: ["2027-03-29", 1, ["D:III.6"]] }) === "ruang!", "angkatan berbeda di ruang yang sama: ruang bentrok");
ok(uji({ SIG: ["2027-04-01", 1, ["D:III.6"]] }) === "libur!" && uji({ SIG: ["2027-04-03", 1, ["D:III.6"]] }) === "libur!" && uji({ SIG: ["2027-04-03", 1, ["D:III.6"]] }, { ...at, sabtu: true }) === "" && uji({ SIG: ["2027-04-12", 1, ["D:III.6"]] }) === "libur!", "tanggal merah, Sabtu, dan di luar masa ujian");
ok(uji({ SIG: ["2027-03-29", 1, ["D:III.6"]], FOTO: ["2027-03-29", 2, ["D:III.6"]], TUNGGAL: ["2027-03-29", 3, ["D:III.6"]] }, { ...at, sesi: [...at.sesi, ["13:00", "15:00"]] }) === "padat,padat,padat", "tiga ujian sehari: perhatian untuk ketiganya");
ok(uji({ SIG: ["2027-03-29", 1, ["D:III.6"]], S2A: ["2027-03-29", 1, []] }) === "dosen,tanparuang", "dosen menguji dua MK bersamaan dan ujian tanpa ruang: perhatian");
ok(uji({ SIG: ["2027-03-29", 1, ["D:III.6"]] }, { ...at, isi: 50 }) === "kapasitas!", "isi ruang 50 persen: 190 kursi dihitung 95");

const un2 = A.unitUjian(K2), at3 = { ...at, sesi: [...at.sesi, ["13:00", "15:00"]] }, u2 = (o, x = at3, k = K2) => uji(o, x, k, un2);
ok(u2({ SATU: ["2027-03-29", 1, [S0]], FOTO: ["2027-03-29", 1, ["D:III.6"]] }) === "ulang" && u2({ P1: ["2027-03-29", 1, ["D:III.6"]], W8: ["2027-03-29", 1, ["D:III.5"]] }) === "lintas" && u2({ P1: ["2027-03-29", 1, ["D:III.6"]], FOTO: ["2027-03-29", 1, [S0]] }) === "" && u2({ SATU: ["2027-03-29", 1, [S0]], SIGIUP: ["2027-03-29", 1, ["D:III.5"]] }) === "", "ujian MK yang diulang atau pilihan lintas semester di sesi yang sama: perhatian; beda program tidak");
ok(u2({ SIG: ["2027-04-02", 1, ["D:III.6"]] }, { ...at, sesi: [["10:30", "12:30"]] }) === "jam!" && u2({ SIG: ["2027-04-02", 3, ["D:III.6"]] }) === "" && u2({ SIG: ["2027-04-02", 2, ["D:III.6"]] }) === "", "sesi ujian tidak boleh memotong salat Jumat 11.30-13.00");
for (let u = 0; u < 200; u++) {
  const k = A.siapkan({ ...D2, semester: { ...D2.semester, aturan: aturAcak([], []) } }), un = A.unitUjian(k), pos = new Map(), a = { ...at3, maks: pilih([1, 2]) };
  un.forEach((x) => { if (acak() < 0.8) pos.set(x.id, { t: pilih(["2027-03-29", "2027-03-30", "2027-04-02"]), i: pilih([1, 2, 3]), r: pilih([["D:III.6"], ["D:III.5", S0], []]) }); });
  const id = pilih([...pos.keys()]), milik = (h) => [...h.keras, ...h.lunak, ...h.imbauan].filter((m) => m.a === id || m.b === id).map((m) => `${m.kunci}#${m.tk}`).sort();
  assert.deepStrictEqual(semuaKunci(A.cekUjian(k, un, pos, a, id, pos.get(id))).sort(), milik(A.periksaUjian(k, un, pos, a)), `cekUjian berbeda (putaran ${u})`);
}
ok(true, "200 jadwal ujian acak: cekUjian = masalah milik ujian itu di pemeriksaan penuh");

/* rencana impor */
const m2 = (id, o) => ({ id, kode: id, nama: id, sks: 2, ke: 4, sifat: "W", kurikulum: "S1-2026", jenjang: "S1", tahun: 2026, ta: false, praktikum: 0, tawar: false, pengampu: [], ada: [], ...o });
const kat = { bm: {}, mk: [m2("WAJIB"), m2("GANJIL", { ke: 3 }), m2("PILIHAN", { ke: 6, sifat: "PW", tawar: true, pengampu: ["clv"] }), m2("Pemrograman Komputer", { sks: 3, praktikum: 1, ke: 2 }), m2("Kerja Praktik", { ke: 6 }), m2("LAMA", { tahun: 2021, kurikulum: "S1-2021" }), m2("TANPASKS", { sks: null }), m2("SUDAH", { ada: ["S1"] }), m2("S2X", { jenjang: "S2", ke: null, sifat: null, tahun: 2021 })] };
const rencana = (k, p = "S1", o) => A.rencanaImpor(k, D.semester, p, o), terpilih = (rs) => rs.filter((r) => r.pilih).map((r) => r.nama).sort().join();
ok(terpilih(rencana({ ...kat, mk: kat.mk.map((m) => ({ ...m, tawar: false })) })) === "Pemrograman Komputer,WAJIB", "tanpa sumber lain: MK wajib semester genap kurikulum terbaru");
ok(terpilih(rencana(kat)) === "PILIHAN" && rencana(kat).find((r) => r.nama === "PILIHAN").kelas[0].dosen[0] === "clv", "ada penawaran SIPORTO: itu yang dipilih, pengampunya ikut");
const w = rencana(kat).find((r) => r.nama === "WAJIB"), pk = rencana(kat).find((r) => r.nama === "Pemrograman Komputer"), pl = rencana(kat).find((r) => r.nama === "PILIHAN"), iup = rencana(kat, "IUP").find((r) => r.nama === "WAJIB");
ok(w.kelas.map((k) => k.label + k.kuota).join() === "A70,B70" && pl.kelas.map((k) => k.label + k.kuota).join() === "A70" && iup.kelas.map((k) => k.label + k.kuota).join() === "IUP15", "bawaan: wajib A & B (70), pilihan A (70), IUP satu kelas (15)");
ok(pk.teori === 2 && pk.praktikum === 1 && pk.kelas.map((k) => k.jenis[0] + k.label).join() === "tA,tB,pA,pB", "MK gabungan: kelas teori dan praktikum A & B");
ok(terpilih(rencana(kat, "IUP")) === "", "IUP tanpa Beban Mengajar: tidak ada yang dicentang otomatis");
const bm = { ...kat, bm: { "S1|WAJIB": { ke: 6, sks: 3, sifat: null, kelas: [{ label: "A", n: 1, luar: null, dosen: ["hst", "clv"] }, { label: "B", n: 1, luar: "MIPA", dosen: [] }] }, "S1|LAMA": { ke: 8, sks: null, sifat: "W", kelas: [{ label: "A", n: 3, luar: null, dosen: ["tad"] }] } } }, rb = rencana(bm);
ok(terpilih(rb) === "LAMA,WAJIB" && rb.find((r) => r.nama === "WAJIB").ke === 6 && rb.find((r) => r.nama === "WAJIB").sksBm === 3 && rb.find((r) => r.nama === "WAJIB").kelas[1].luar === "MIPA", "ada Beban Mengajar: MK, semester, kelas & dosennya dari sana; beda SKS ditandai");
ok(rb.find((r) => r.nama === "LAMA").kelas.map((k) => k.label).join() === "A,B,C" && terpilih(rencana(bm, "S1", { pakaiBm: false })) === "PILIHAN", "jumlah kelas 3 menjadi A, B, C; sumber Beban Mengajar bisa dimatikan");

const kf = { bm: {}, mk: [m2("Kalkulus", { ke: 2, sks: 3 }), m2("Geologi", { ke: 2, sks: 3 })] }, rf = A.rencanaImpor(kf, { ...D.semester, aturan: ATUR }, "S1"), ri = A.rencanaImpor(kf, { ...D.semester, aturan: ATUR }, "IUP");
ok(rf[1].nama === "Kalkulus" && rf[1].kelas.every((k) => k.pola.join() === "3") && rf[1].bracket.sesi === 1 && rf[0].kelas.every((k) => !k.pola) && ri.every((r) => !r.bracket), "impor MK bersama FT: satu pertemuan utuh 3 slot, MK lain tetap 2 + 1");

/* ------------------------------------------------------------------ B. bandingkan dengan SQL */
const [db, sem] = process.argv.slice(2);
if (db) {
  const q = (sql) => execFileSync("psql", ["-h", "/tmp", "-p", "54329", "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-qAt", "-d", db], { input: sql, maxBuffer: 1 << 28 }).toString().trim();
  const DB = JSON.parse(q(`select set_config('request.jwt.claims','{"email":"sigitm@ugm.ac.id"}',false); select pesanruang.jd_data('${sem}')`).split("\n").pop()), ruang = [...A.siapkan(DB).ruang.keys()], dep = DB.ruang.map((r) => r.kode), nama = DB.mk.filter((m) => ["S1", "IUP"].includes(m.program)).map((m) => m.nama);
  const bawaan = JSON.parse(q("select private.jd_aturan_bawaan() -> 'tingkat'"));
  assert.deepStrictEqual(Object.entries(bawaan).sort(), A.ATURAN.filter((a) => !a.tetap).map((a) => [a.id, a.tk]).sort()); ok(A.ATURAN.filter((a) => a.tetap).every((a) => q(`select private.jd_tingkat('{"tingkat":{"${a.id}":0}}', '${a.id}')`) === "3"), "daftar aturan dan tingkat bawaan: halaman = database");
  const d = (r) => (r && r[0] === "D" ? `'${r.slice(2)}'` : "null"), l = (r) => (r && r[0] === "L" ? `'${r.slice(2)}'` : "null"), sq = (x) => JSON.stringify(x).replace(/'/g, "''");
  const jalur = (k) => /^(ulang|lintas)\|[^|]+\|(teori|praktikum)\||^maks/.test(k);         // jalur mengulang: halaman menunjuk bloknya, database cukup kuncinya
  const bandingkan = (js, out, ket) => {
    const a = new Map([...js.keras, ...js.lunak, ...js.imbauan].map((m) => [m.kunci, `${m.keras}|${jalur(m.kunci) ? "|" : `${m.a}|${m.b || ""}`}`])), b = new Map(out.map((x) => { const i = x.lastIndexOf("#"); return [x.slice(0, i), x.slice(i + 1)]; }));
    assert.deepStrictEqual([...a].sort(), [...b].sort(), ket); return a.size;
  };
  // semester dan sifat MK ikut diacak supaya semua hubungan antarangkatan muncul
  const acakMk = () => DB.mk.map((m) => (acak() < 0.4 ? { ...m, ke: pilih([null, 2, 4, 5, 6, 8]), sifat: pilih(["W", "PW", "P", "U"]) } : m)), sqlMk = (xs) => `update pesanruang.jd_mk m set semester_ke = v.ke, sifat = v.sifat from (values ${xs.map((m) => `('${m.id}'::uuid, ${m.ke === null ? "null" : m.ke}::smallint, '${m.sifat}')`).join(",")}) v(id, ke, sifat) where m.id = v.id;`;
  let total = 0, jam = 0, jenisMuncul = new Set();
  for (let u = 0; u < 120; u++) {
    const aturan = u < 8 ? DB.semester.aturan : aturAcak(nama, dep), mks = u < 8 ? DB.mk : acakMk(), KB = A.siapkan({ ...DB, mk: mks.map((m) => ({ ...m })), semester: { ...DB.semester, aturan } });
    const pos = new Map(); KB.blok.forEach((b) => { if (acak() < 0.15) return; pos.set(b.key, { h: pilih([1, 1, 2, 3, 5, 6]), s: 1 + Math.floor(acak() * (13 - b.lama)), r: acak() < 0.08 ? null : pilih(ruang), a: b.jenis === "praktikum" && acak() < 0.5 ? pilih(dep) : null }); });
    const js = A.periksa(KB, pos), val = [...pos].map(([k, p]) => `('${k.split(":")[0]}'::uuid,${k.split(":")[1]},${p.h},${p.s},${d(p.r)}::text,${l(p.r)}::uuid,${p.a ? `'${p.a}'` : "null"}::text)`).join(",");
    [...js.keras, ...js.lunak, ...js.imbauan].forEach((m) => jenisMuncul.add(m.jenis));
    const out = q(`begin; ${sqlMk(mks)} update pesanruang.jd_semester set aturan = '${sq(aturan)}' where kode = '${sem}'; insert into pesanruang.jd_simulasi(semester,jenis,nama) values ('${sem}','kuliah','banding') returning id \\gset\ninsert into pesanruang.jd_posisi(simulasi_id,kelas_id,ke,hari,slot,ruang,ruang_luar,arah) select :'id', * from (values ${val}) v; select kunci||'#'||keras||'|'||coalesce(a,'')||'|'||coalesce(b,'') from private.jd_periksa(:'id');
      select 'JAM='||x.b||'='||to_char(w.mulai,'HH24:MI')||'-'||to_char(w.selesai,'HH24:MI') from private.jd_blok(:'id') x join pesanruang.jd_mk m on m.id = x.mk join siporto.mata_kuliah n on n.id = m.mk_id cross join pesanruang.jd_semester s cross join lateral private.jd_waktu(private.jd_ft(s.aturan, x.program, n.nama), x.hari, x.slot, x.lama) w where s.kode = '${sem}'; rollback;`).split("\n").filter(Boolean);
    total += bandingkan(js, out.filter((x) => !x.startsWith("JAM=")), `jadwal acak ${u}`);
    out.filter((x) => x.startsWith("JAM=")).forEach((x) => { const [, k, w] = x.split("="); assert.strictEqual(A.waktuBlok(KB, KB.blok.get(k), pos.get(k)).join("-"), w, `jam ${k}`); jam++; });
  }
  ok(jenisMuncul.size === 23, `120 jadwal kuliah dengan aturan acak (${total} masalah, ${jenisMuncul.size} dari 23 jenis): hasil halaman = hasil database`);
  ok(jam > 1000, `jam nyata ${jam} pertemuan (jam fakultas atau jam slot): halaman = database`);
  total = 0; jenisMuncul = new Set(); const c = DB.semester, tg = []; for (let t = Date.parse(c.uts_mulai) - 2 * 864e5; t <= Date.parse(c.uts_selesai) + 2 * 864e5; t += 864e5) tg.push(new Date(t).toISOString().slice(0, 10));
  for (let u = 0; u < 120; u++) {
    const aturan = u < 8 ? DB.semester.aturan : aturAcak(nama, dep), mks = u < 8 ? DB.mk : acakMk(), KB = A.siapkan({ ...DB, mk: mks.map((m) => ({ ...m })), semester: { ...DB.semester, aturan } }), UB = A.unitUjian(KB);
    const libur = [{ t: tg[4], k: "x" }], at2 = { sesi: [["07:15", "09:15"], ["09:30", acak() < 0.5 ? "11:30" : "12:00"], ["13:00", "15:00"]], maks: pilih([1, 2]), isi: pilih([50, 100]), sabtu: acak() < 0.5, mulai: c.uts_mulai, selesai: c.uts_selesai, libur: new Set(libur.map((x) => x.t)) };
    const pos = new Map(), rs = Array.from({ length: 4 }, () => pilih(ruang)); UB.forEach((x) => { if (acak() < 0.9) pos.set(x.id, { t: pilih([tg[0], tg[2], tg[4], tg[6], tg[6]]), i: pilih([1, 2, 2, 3, 4]), r: [...new Set(Array.from({ length: Math.floor(acak() * 3) }, () => pilih(rs)))] }); });   // Sabtu, Senin, libur, Jumat; padat supaya sering bertemu
    const js = A.periksaUjian(KB, UB, pos, at2), lar = (xs, t) => `array[${xs.map((r) => `'${r.slice(2)}'`).join(",")}]::${t}[]`, val = [...pos].map(([k, p]) => `('${k}'::uuid,'${p.t}'::date,${p.i},${lar(p.r.filter((r) => r[0] === "D"), "text")},${lar(p.r.filter((r) => r[0] === "L"), "uuid")})`).join(",");
    [...js.keras, ...js.lunak, ...js.imbauan].forEach((m) => jenisMuncul.add(m.jenis));
    total += bandingkan(js, q(`begin; ${sqlMk(mks)} update pesanruang.jd_semester set libur = '${JSON.stringify(libur)}', aturan = '${sq(aturan)}' where kode = '${sem}'; insert into pesanruang.jd_simulasi(semester,jenis,nama,pengaturan) values ('${sem}','uts','banding','${JSON.stringify({ sesi: at2.sesi, maks: at2.maks, isi: at2.isi, sabtu: at2.sabtu })}') returning id \\gset\ninsert into pesanruang.jd_ujian(simulasi_id,jd_mk,tanggal,sesi,ruang,ruang_luar) select :'id', * from (values ${val}) v; select kunci||'#'||keras||'|'||a||'|'||coalesce(b,'') from private.jd_periksa_ujian(:'id'); rollback;`).split("\n").filter(Boolean), `ujian acak ${u}`);
  }
  ok(jenisMuncul.size === 10, `120 jadwal ujian dengan aturan acak (${total} masalah, ${jenisMuncul.size} dari 10 jenis): hasil halaman = hasil database`);
}
console.log(`LULUS uji_jadwal_aturan (${n})`);
