/* Uji penghitung okupansi: node supabase/tests/uji_okupansi.js
   1. kategori dari nama acara, 2. periode, 3. hitung() dibandingkan dengan cara lambat menit demi menit pada data acak. */
const O = require("../../pesanruang/js/okupansi-hitung.js");
let ok = 0, gagal = 0; const cek = (n, x) => { if (x) { ok++; console.log("OK    " + n); } else { gagal++; console.log("GAGAL " + n); } };

const CONTOH = { kuliah: ["3B Geometri Diferensial", "[KULIAH S2] Seminar 1", "7Sistem Geospasial Terintegrasi", "5 Basisdata Sp", "Kelas Pengganti Hiper A", "Metodologi Penelitian", "Hitung Perataan (Kelas Pengganti)", "IUP1 Statistika", "2IUP Fisika II", "Kuliah Survei Rute Pak Bambang"],
  praktikum: ["4A Praktikum Penginderaan Jauh", "3B Pr Visualisasi Kartografi", "3A Prak Visualisasi Kartografi", "4A Praktikum Survei Terestris II (pengarahan)", "Tutorial Statistika I", "Brifing Prak Survei Kadastral"],
  ujian: ["Ujian Tengah Semester Genap 25/26", "UAS Hitung Perataan (2A, 2B)", "Persiapan Ujian Akhir Semester (UAS)", "ujian Susulan"],
  sidang: ["Seminar Hega N NRW/YUL/HIL", "Pendadaran Iman T", "Ujian Tertutup a.n. Contoh", "Ujian Sempro Tesis Contoh", "Seminar Proposal", "Responsi KP", "Sempro Contoh dkk CAR/ABS"],
  rapat: ["Rapat Persiapan UAS Genap 2025/2026", "RKD bulan Mei", "Pertemuan dengan BPN", "Rapat yudisium dan evaluasi pembelajaran", "Koordinasi KKN", "Diskusi pak ruli", "Rapat Persiapan Pelatihan Penilaian PBB"],
  acara: ["[Konsumsi] Pelatihan Citata DKI", "Ujian Sertifikasi ISI", "Kuliah Umum Wakil Menteri", "[KMTG] Seminar Pengawalan Isu 2026", "Kunjungan SMA Negeri 1 Pandaan", "Talkshow Alumni", "Workshop GAMIT"],
  bimbingan: ["Pengerjaan skripsi angkatan 2019", "Koordinasi Bimbingan Skripsi dan PRGG", "Diskusi RIIM", "Bimbingan Skripsi untuk Revisi pasca Sidang Hasil", "Monitoring Tim Skripsi Angkatan 2022"], lainnya: ["Perbaikan TV", "Agenda Dr. Contoh"] };
Object.entries(CONTOH).forEach(([k, xs]) => { const salah = xs.filter((x) => O.kategori(x, false) !== k); cek(`kategori ${k}: ${xs.length} contoh${salah.length ? ` (salah: ${salah.map((x) => `${x} → ${O.kategori(x, false)}`).join("; ")})` : ""}`, !salah.length); });
cek("pesanan mingguan tanpa kata kunci = kuliah", O.kategori("Survei Rute", true) === "kuliah" && O.kategori("Survei Rute", false) === "lainnya" && O.kategori("Seminar 1 S2 MBR", true) === "kuliah" && O.kategori("Maintenance PC Kampus", true) === "lainnya");

const P = (j, t) => { const p = O.periode(j, t); return `${p.dari}..${p.sampai}`; };
cek("minggu Senin–Minggu, lintas tahun", P("minggu", "2027-01-02") === "2026-12-28..2027-01-03" && P("minggu", "2027-01-03") === "2026-12-28..2027-01-03");
cek("bulan, termasuk Februari kabisat", P("bulan", "2028-02-10") === "2028-02-01..2028-02-29");
cek("3 bulan mengikuti semester", P("tiga", "2026-08-31") === "2026-08-01..2026-10-31" && P("tiga", "2027-01-02") === "2026-11-01..2027-01-31" && P("tiga", "2027-02-01") === "2027-02-01..2027-04-30" && P("tiga", "2027-07-31") === "2027-05-01..2027-07-31");
cek("semester gasal Agu–Jan, genap Feb–Jul", P("semester", "2027-01-31") === "2026-08-01..2027-01-31" && O.periode("semester", "2027-01-31").gasal && O.periode("semester", "2027-01-31").ta === "2026/2027" && P("semester", "2027-02-01") === "2027-02-01..2027-07-31" && !O.periode("semester", "2027-02-01").gasal && O.periode("semester", "2027-07-31").ta === "2026/2027");
cek("1 tahun = tahun ajaran", P("tahun", "2027-07-31") === "2026-08-01..2027-07-31" && P("tahun", "2026-08-01") === "2026-08-01..2027-07-31");
cek("geser maju lalu mundur kembali ke periode semula", ["hari", "minggu", "bulan", "tiga", "semester", "tahun"].every((j) => ["2027-01-31", "2026-08-01", "2028-02-29"].every((t) => P(j, O.geser(j, O.geser(j, t, 1), -1)) === P(j, t) && P(j, O.geser(j, t, 1)) > P(j, t))));

/* ---- hitung() lawan cara lambat ---- */
let b = 12345; const acak = (n) => { b = (b * 1103515245 + 12345) % 2147483648; return Math.floor((b / 2147483648) * n); };
function data(n) {
  const acara = ["Rapat A", "3A Kuliah Uji", "Praktikum X", "UTS Y", "Seminar Z", "Pelatihan W", "Bimbingan V", "Hal lain"], pesanan = [];
  for (let i = 0; i < n; i++) { const m = 360 + acak(160) * 5, s = Math.min(1435, m + 5 + acak(60) * 5); pesanan.push([acak(5), acak(60), m, s, acak(acara.length), 0, acak(4) ? 5 + acak(60) : null]); }
  return { dari: "2026-12-07", sampai: "2027-02-04", hari_ini: "2027-01-02", kategori: {}, acara, ruang: ["R1", "R2", "R3", "R4", "R5"].map((r, i) => [r, r, i < 3 ? "kuliah" : "sidang", 20 * (i + 1), true]), pesanan: pesanan.sort((p, q) => p[1] - q[1] || p[2] - q[2]) };
}
function lambat(D, S) {
  const n = S.ruang.length, R = S.ruang.map(() => ({ pakai: 0, kat: new Float64Array(8) })), bersama = new Float64Array(n + 1), sel = {}; let hari = 0;
  for (let t = S.dari; t <= S.sampai; t = O.geserHari(t, 1)) {
    const w = O.dow(t), h = Math.round((Date.parse(t) - Date.parse(D.dari)) / 864e5); if (w === 7 || (w === 6 && !S.sabtu) || (S.libur && S.libur.has(t))) continue; hari++;
    for (let m = S.mulai; m < S.selesai; m++) {
      let k = 0; S.ruang.forEach((r, i) => { const ada = D.pesanan.filter((p) => p[1] === h && p[0] === r && p[2] <= m && m < p[3]); if (ada.length) { k++; R[i].pakai++; sel[`${w}|${Math.floor(m / 60)}`] = (sel[`${w}|${Math.floor(m / 60)}`] || 0) + 1; } }); bersama[k]++;
    }
  }
  return { R, bersama, sel, hari };
}
let beda = 0, lebih = 0; const ULANG = 12;
for (let u = 0; u < ULANG; u++) {
  const D = data(40 + u * 25), X = O.siapkan(D), S = { dari: O.geserHari(D.dari, acak(9)), sampai: O.geserHari(D.dari, 20 + acak(38)), mulai: [420, 435, 480][u % 3], selesai: [1140, 1020, 1110][u % 3], sabtu: u % 2 === 0, libur: u % 4 === 1 ? new Set(["2026-12-25", "2027-01-01"]) : null, butir: ["minggu", "hari", "jam"][u % 3], ruang: u % 3 ? [0, 1, 2, 3, 4] : [1, 3] };
  const a = O.hitung(X, S), c = lambat(D, S), sama = (x, y) => Math.abs(x - y) < 1e-6;
  const cocok = a.hari === c.hari && a.R.every((x, i) => sama(x.pakai, c.R[i].pakai) && sama([...x.kat].reduce((p, q) => p + q, 0), x.pakai) && sama([...x.sel].reduce((p, q) => p + q, 0), x.pakai) && sama([...x.acara.values()].reduce((p, q) => p + q.menit, 0), x.pakai))
    && [...a.bersama].every((m, i) => sama(m, c.bersama[i])) && Object.entries(c.sel).every(([k, v]) => { const [w, j] = k.split("|").map(Number); return sama(a.sel[(w - 1) * a.nj + j - a.j0], v); })
    && sama(a.tren.reduce((p, x) => p + x.pakai, 0), a.pakai) && sama(a.tren.reduce((p, x) => p + x.sedia, 0), a.total) && a.puncak.n === Math.max(0, ...[...c.bersama].map((m, i) => (m > 0 ? i : 0)));
  if (!cocok) beda++; if (a.R.some((x) => x.okupansi > 1 + 1e-9)) lebih++;
}
cek(`${ULANG} papan acak: terpakai, per jam, bersamaan, tren, dan puncak sama dengan hitungan menit demi menit`, beda === 0);
cek("pesanan bertumpuk dihitung sekali, tidak pernah lewat 100%", lebih === 0);
const D1 = { dari: "2027-01-04", sampai: "2027-01-10", hari_ini: "2027-01-05", kategori: { "rapat a": "acara" }, acara: ["Rapat  A"], ruang: [["R1", "R1", "kuliah", 50, true]], pesanan: [[0, 0, 360, 480, 0, 0, 25], [0, 0, 1080, 1260, 0, 0, null], [0, 6, 600, 660, 0, 0, null]] };
const h1 = O.hitung(O.siapkan(D1), { dari: "2027-01-04", sampai: "2027-01-10", mulai: 420, selesai: 1140, sabtu: true, libur: null, butir: "hari", ruang: [0] });
cek("contoh tangan: 2 jam dari 72 jam, 4 jam di luar hitungan, kursi 50%", h1.hari === 6 && h1.sedia === 4320 && h1.pakai === 120 && h1.R[0].luar === 240 && h1.R[0].kursi === 0.5);
cek("kategori manual mengalahkan pengenalan otomatis", h1.R[0].dominan === O.KATEGORI.findIndex((k) => k.id === "acara"));
console.log(`\n${ok} OK, ${gagal} GAGAL`); process.exit(gagal ? 1 : 0);
