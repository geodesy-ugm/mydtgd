/* ==========================================================================
   Okupansi Ruang — dashboard eksekutif pemakaian ruang (bagian dari Pesan Ruang, MyDTGD v2.0)
   --------------------------------------------------------------------------
   Data: satu RPC pesanruang.okupansi(dari, sampai), diambil sekali untuk dua tahun ajaran. Semua pengaturan dihitung di browser
   lewat okupansi-hitung.js, jadi mengganti periode, jam, atau jenis ruang tidak menunggu server.
   Akses ditegakkan di database (aplikasi core "okupansi"). Pilihan tersimpan di alamat halaman (#…), jadi tautannya bisa dibagikan.
   Semua teks dari database di-escape sebelum masuk ke HTML.
   ========================================================================== */
(function () {
  "use strict";
  const U = window.PR, O = window.Okupansi, { esc } = U, $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const VERSI = new URL(document.currentScript.src).search;
  const PERIODE = [["hari", "Hari"], ["minggu", "Minggu"], ["bulan", "Bulan"], ["tiga", "3 bulan"], ["semester", "1 semester"], ["tahun", "1 tahun"], ["bebas", "Rentang lain"]];
  const KELOMPOK = [["semua", "Semua ruang", "ruang"], ["kuliah", "Ruang kuliah", "ruang kuliah"], ["sidang", "Ruang sidang", "ruang sidang"], ["lab", "Laboratorium", "laboratorium"]];
  const JENIS = { kuliah: "Kuliah", sidang: "Sidang", lab: "Laboratorium", lainnya: "Lainnya" }, K = O.KATEGORI, HARI = ["", ...U.HARI.slice(1), "Minggu"];
  const RAMP = ["#e6f0fd", "#cce3fd", "#b6d5f8", "#9dc8f7", "#84b9f3", "#6aabf1", "#519ced", "#338ced", "#2370cd", "#1b64be", "#1757ac", "#0f4a96", "#0e3d7e"];
  const BAWAAN = { p: "semester", t: "", dari: "", sampai: "", k: "semua", j0: 7, j1: 19, sabtu: 1, libur: 0, penuh: 0, urut: "tinggi", tampil: "semua", rendah: 50, tinggi: 95, warna: 1 };
  const S = { ...BAWAAN };
  let D = null, X = null, libur = {}, H = null, P = null, fokus = null;

  /* ------------------------------------------------------------------ tulisan */
  const angka = (n, d = 0) => n.toLocaleString("id-ID", { minimumFractionDigits: d, maximumFractionDigits: d });
  const persen = (x) => `${angka(x * 100, x > 0 && x < 0.9995 ? 1 : 0)}%`;
  const jam = (menit) => { const j = menit / 60; return angka(j, j > 0 && j < 100 && Math.abs(j - Math.round(j)) > 0.04 ? 1 : 0); };
  const pukul = (m) => `${U.pad(Math.floor(m / 60))}.${U.pad(m % 60)}`;
  const tgl = (t) => U.tglPendek(U.dariIso(t)), hariTgl = (t) => `${HARI[O.dow(t)]} ${tgl(t)}`;
  const rentang = (a, b) => (a === b ? hariTgl(a) : `${a.slice(0, 4) === b.slice(0, 4) ? tgl(a).replace(/ \d{4}$/, "") : tgl(a)} – ${tgl(b)}`);
  const namaPeriode = (jenis, p) => {
    const a = U.dariIso(p.dari), b = U.dariIso(p.sampai);
    if (jenis === "hari") return U.tglPanjang(a);
    if (jenis === "bulan") return `${U.BULAN[a.getMonth()]} ${a.getFullYear()}`;
    if (jenis === "tiga") return `${U.BULAN[a.getMonth()].slice(0, 3)}${a.getFullYear() === b.getFullYear() ? "" : ` ${a.getFullYear()}`} – ${U.BULAN[b.getMonth()].slice(0, 3)} ${b.getFullYear()}`;
    if (jenis === "semester") return `Semester ${p.gasal ? "Gasal" : "Genap"} ${p.ta}`;
    if (jenis === "tahun") return `Tahun ajaran ${p.ta}`;
    return rentang(p.dari, p.sampai);
  };
  const toast = (teks, jenis = "") => { const t = document.createElement("div"); t.className = `toast ${jenis}`; t.textContent = teks; $("#toastZone").append(t); setTimeout(() => t.remove(), jenis === "bad" ? 7000 : 3600); };
  const galat = (e) => (/Could not find the function|PGRST202|42883/i.test(`${e.message}${e.code}`) ? "Fungsi okupansi belum ada di database. Jalankan 20270102000100_pesanruang_okupansi.sql di SQL Editor Supabase." : U.pesanError(e));

  /* ------------------------------------------------------------------ pilihan di alamat halaman */
  function bacaAlamat() {
    Object.assign(S, BAWAAN);
    new URLSearchParams(location.hash.slice(1)).forEach((v, k) => {
      if (!(k in BAWAAN)) return;
      if (typeof BAWAAN[k] === "number") { const n = Number(v); if (Number.isFinite(n)) S[k] = n; } else S[k] = v;
    });
    const sah = (xs, v) => xs.some((x) => x[0] === v), tanggal = /^\d{4}-\d{2}-\d{2}$/;
    if (!sah(PERIODE, S.p)) S.p = BAWAAN.p; if (!sah(KELOMPOK, S.k)) S.k = BAWAAN.k;
    ["t", "dari", "sampai"].forEach((k) => { if (!tanggal.test(S[k]) || Number.isNaN(Date.parse(S[k]))) S[k] = ""; });
    S.j0 = Math.min(18, Math.max(6, Math.round(S.j0))); S.j1 = Math.min(22, Math.max(S.j0 + 1, Math.round(S.j1)));
    if (S.p === "bebas" && (!S.dari || !S.sampai || S.sampai < S.dari)) S.p = BAWAAN.p;
  }
  function tulisAlamat() {
    const q = new URLSearchParams(); Object.keys(BAWAAN).forEach((k) => { if (S[k] !== BAWAAN[k] && !(k === "t" && (S.p === "bebas" || sama(S.t)))) q.set(k, S[k]); });
    if (S.p !== "bebas") { q.delete("dari"); q.delete("sampai"); }
    history.replaceState(null, "", `${location.pathname}${location.search}${q.toString() ? `#${q}` : ""}`);
  }
  const sama = (t) => !t || (D && S.p !== "bebas" && O.periode(S.p, t).dari === O.periode(S.p, D.hari_ini).dari);

  /* ------------------------------------------------------------------ hitung */
  /** Bagian periode yang dihitung. Periode sebulan ke atas yang masih berjalan dihitung sampai hari ini, kecuali S.penuh;
      bagian sebelum data Pesan Ruang mulai lengkap tidak ikut, supaya ruang tidak tampak kosong karena datanya memang belum ada. */
  function bagian(p, jenis) {
    const b = { dari: p.dari, sampai: p.sampai, sebab: "" }, mulai = D.data_mulai;
    if (mulai && p.dari < mulai && p.sampai >= mulai) { b.dari = mulai; b.sebab = "data"; }
    if (!S.penuh && !["hari", "minggu"].includes(jenis) && p.dari <= D.hari_ini && p.sampai > D.hari_ini) { b.sampai = D.hari_ini; b.sebab = b.sebab ? "keduanya" : "kini"; }
    return b;
  }
  const ruangTerpilih = () => X.ruang.filter((r) => S.k === "semua" || r.kelompok === S.k).map((r) => r.i);
  const setelan = (b, butir, ruang) => ({ dari: b.dari, sampai: b.sampai, mulai: S.j0 * 60, selesai: S.j1 * 60, sabtu: !!S.sabtu, butir, ruang, libur: S.libur ? new Set(Object.keys(libur).filter((t) => libur[t] && libur[t].holiday === true)) : null });
  function periodeLalu(p) {
    if (S.p !== "bebas") return O.periode(S.p, O.geser(S.p, S.t, -1));
    const n = Math.round((Date.parse(p.sampai) - Date.parse(p.dari)) / 864e5) + 1; return { dari: O.geserHari(p.dari, -n), sampai: O.geserHari(p.dari, -1) };
  }
  async function pastikanData(dari, sampai) {
    if (D && D.dari <= dari && D.sampai >= sampai) return;
    const kini = (D && D.hari_ini) || U.iso(new Date()), ta = O.periode("tahun", kini); let a = O.periode("tahun", O.geserHari(ta.dari, -1)).dari, b = ta.sampai;      // dua tahun ajaran
    if (dari < a || sampai > b) { a = O.periode("tahun", dari).dari; b = O.periode("tahun", sampai).sampai; if (Date.parse(b) - Date.parse(a) > 800 * 864e5) { a = dari; b = sampai; } }
    document.body.classList.add("ok-sibuk");
    try { D = await U.rpc("okupansi", { p_dari: a, p_sampai: b }); X = O.siapkan(D); } finally { document.body.classList.remove("ok-sibuk"); }
  }
  async function perbarui() {
    if (!S.t) S.t = D ? D.hari_ini : U.iso(new Date());
    const p = S.p === "bebas" ? { dari: S.dari, sampai: S.sampai } : O.periode(S.p, S.t), q = periodeLalu(p);
    try { await pastikanData(q.dari, p.sampai); } catch (e) { toast(galat(e), "bad"); if (!X) throw e; return; }
    const b = bagian(p, S.p), lama = (Date.parse(b.sampai) - Date.parse(b.dari)) / 864e5, ruang = ruangTerpilih();
    P = { ...p, b, nama: namaPeriode(S.p, p), nanti: p.dari > D.hari_ini, kosong: !!D.data_mulai && p.sampai < D.data_mulai };
    H = O.hitung(X, setelan(b, lama < 1 ? "jam" : lama < 32 ? "hari" : "minggu", ruang));
    const c = bagian(q, "bulan"), h0 = D.data_mulai && c.sampai >= D.data_mulai ? O.hitung(X, setelan(c, "minggu", ruang)) : null;
    H.lalu = h0 && h0.pakai && O.hariBerisi(X, c.dari, c.sampai) >= Math.max(1, h0.hari * 0.25) ? { h: h0, nama: namaPeriode(S.p, q) } : null;
    H.R.forEach((x, i) => { x.beda = H.lalu ? x.okupansi - H.lalu.h.R[i].okupansi : null; });
    tulisAlamat(); gambar();
  }
  const KELAS = { rendah: (x) => x.okupansi * 100 < S.rendah, tinggi: (x) => x.okupansi * 100 >= S.tinggi, semua: () => true };
  const URUT = { tinggi: (a, b) => b.okupansi - a.okupansi || a.ruang.i - b.ruang.i, rendah: (a, b) => a.okupansi - b.okupansi || a.ruang.i - b.ruang.i, nama: (a, b) => a.ruang.i - b.ruang.i };
  const tersaring = () => H.R.filter(KELAS[S.tampil] || KELAS.semua).sort(URUT[S.urut] || URUT.tinggi);

  /* ------------------------------------------------------------------ potongan gambar */
  const seg = (nama, label, isi, kini, kelas = "") => `<div class="ok-seg ${kelas}" role="group" aria-label="${label}">${isi.map(([v, t]) => `<button type="button" data-${nama}="${v}" aria-pressed="${v === kini}">${t}</button>`).join("")}</div>`;
  const ikon = (d) => `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${d}"></path></svg>`;
  const warnaPanas = (v) => (v <= 0 ? ["#f6f8fb", "#64748b"] : ((i) => [RAMP[i], i >= 8 ? "#fff" : "#0f172a"])(Math.min(12, Math.floor(v * 13))));
  const titik = (k) => `<i style="--c:var(--k${k})"></i>`, sebutan = () => KELOMPOK.find((x) => x[0] === S.k)[2];
  const dominan = (x) => (x.dominan < 0 ? '<span class="ok-dom">Tidak dipakai</span>' : `<span class="ok-dom">${titik(x.dominan)}${K[x.dominan].nama} ${angka((x.kat[x.dominan] / x.pakai) * 100)}%</span>`);
  const beda = (b) => (b == null ? "–" : `${b > 0.0005 ? "▲ +" : b < -0.0005 ? "▼ −" : ""}${angka(Math.abs(b * 100), 1)}`);

  function tabelPanas(h, n, keterangan) {
    const jamKe = [...Array(h.nj).keys()], hari = [1, 2, 3, 4, 5, 6].filter((w) => w < 6 || S.sabtu);
    return `<div class="ok-gulir"><table class="ok-panas"><caption class="ok-sr">${esc(keterangan)}</caption><thead><tr><th scope="col"><span class="ok-sr">Hari</span></th>${jamKe.map((j) => `<th scope="col">${U.pad(h.j0 + j)}</th>`).join("")}</tr></thead>
      <tbody>${hari.map((w) => `<tr><th scope="row">${HARI[w]}</th>${jamKe.map((j) => {
        const c = (w - 1) * h.nj + j, ada = h.sediaSel[c] * n; if (!ada) return '<td style="background:#f6f8fb;color:#94a3b8" data-tip="Tidak ada hari yang dihitung">–</td>';
        const v = h.sel[c] / ada, [bg, fg] = warnaPanas(v), pk = `${HARI[w]} ${pukul((h.j0 + j) * 60)}–${pukul((h.j0 + j + 1) * 60)}`;
        return `<td style="background:${bg};color:${fg}" data-tip="${esc(`${pk}|Okupansi|${persen(v)}${n > 1 ? `|Rata-rata terpakai|${angka(v * n, 1)} dari ${n} ruang|Masih kosong|${angka(n - v * n, 1)} ruang` : `|Terpakai|${jam(h.sel[c])} dari ${jam(ada)} jam`}`)}">${angka(v * 100)}</td>`;
      }).join("")}</tr>`).join("")}</tbody></table></div>
      <div class="ok-skala"><span>0%</span><i style="background:linear-gradient(90deg,#f6f8fb,${RAMP.join(",")})"></i><span>100% waktu terpakai</span></div>`;
  }
  /** Grafik kolom kecil. isi: [{ v: 0–1, tip, kelas, atas: teks di atas kolom, bawah: teks sumbu }] */
  function kolom(isi, label, { judulX = "", kiri = false } = {}) {
    const puncak = Math.max(0.0001, ...isi.map((x) => x.v)), atas = [0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.8, 1].find((x) => x >= puncak * 1.02) || 1;
    return `<div class="ok-kolom" role="img" aria-label="${esc(label)}"><div class="bidang">${[0.5, 1].map((g) => `<div class="kisi" style="bottom:${g * 100}%"><span>${angka(atas * g * 100, atas * g * 100 % 1 ? 1 : 0)}%</span></div>`).join("")}
      ${isi.map((x) => `<div class="k ${x.kelas || ""}" data-tip="${esc(x.tip)}"><i style="height:${(x.v / atas) * 100}%"></i>${x.atas ? `<b style="bottom:${(x.v / atas) * 100}%">${x.atas}</b>` : ""}</div>`).join("")}</div>
      <div class="bawah${kiri ? " kiri" : ""}" aria-hidden="true">${isi.map((x) => `<span>${x.bawah ?? ""}</span>`).join("")}</div>${judulX ? `<p class="judul-x">${judulX}</p>` : ""}</div>`;
  }
  function barisKegiatan(daftar, n, ruangIkut) {                                               // ruangIkut: kolom ruang (di rincian satu ruang tidak perlu)
    if (!daftar.length) return '<p class="ok-kosong">Tidak ada kegiatan pada jam yang dihitung.</p>';
    return `<div class="ok-gulir"><table class="ok-tabel"><thead><tr><th>Kegiatan</th>${ruangIkut ? "<th>Ruang</th>" : ""}<th>Kategori</th><th class="a">Berapa kali</th><th class="a">Jam</th></tr></thead><tbody>${daftar.slice(0, n).map((g) => `<tr>
      <td class="acara">${esc(X.acara[g.a])}</td>${ruangIkut ? `<td>${esc(U.ringkasRuang(g.ruang))}</td>` : ""}
      <td><span class="ok-kat">${titik(g.k)}${D.ubah ? `<select data-acara="${g.a}" aria-label="Kategori ${esc(X.acara[g.a])}">${K.map((k) => `<option value="${k.id}" ${k.i === g.k ? "selected" : ""}>${k.nama}</option>`).join("")}</select>` : K[g.k].nama}</span></td>
      <td class="a">${g.kali}</td><td class="a"><b>${jam(g.menit)}</b></td></tr>`).join("")}</tbody></table></div>`;
  }

  /* ------------------------------------------------------------------ bagian halaman */
  function bagianAlat() {
    const pil = (id, dari, sampai, v) => `<select id="${id}">${[...Array(sampai - dari + 1).keys()].map((i) => i + dari).map((j) => `<option value="${j}" ${j === v ? "selected" : ""}>${pukul(j * 60)}</option>`).join("")}</select>`;
    const berubah = ["j0", "j1", "sabtu", "libur", "penuh", "rendah", "tinggi"].some((k) => S[k] !== BAWAAN[k]);
    const berjalan = !["hari", "minggu"].includes(S.p) && P.dari <= D.hari_ini && P.sampai > D.hari_ini, b = P.b;
    const sebab = { kini: "karena periode ini masih berjalan", data: `karena data Pesan Ruang lengkap mulai ${tgl(D.data_mulai)}`, keduanya: `karena data lengkap mulai ${tgl(D.data_mulai)} dan periode ini masih berjalan` }[b.sebab];
    return `<section class="ok-kartu ok-alat" aria-label="Pengaturan hitungan">
      <div class="ok-baris">${seg("p", "Periode", PERIODE, S.p)}${S.p === "bebas" ? `<span class="ok-isian"><label for="dDari">Dari</label><input type="date" id="dDari" value="${S.dari}"><label for="dSampai">sampai</label><input type="date" id="dSampai" value="${S.sampai}"></span>`
        : `<div class="ok-geser"><button type="button" class="panah" data-geser="-1" aria-label="Periode sebelumnya">${ikon("M15 18l-6-6 6-6")}</button><strong aria-live="polite">${esc(P.nama)}</strong><button type="button" class="panah" data-geser="1" aria-label="Periode berikutnya">${ikon("M9 18l6-6-6-6")}</button>${sama(S.t) ? "" : '<button type="button" class="btn-mini" data-geser="0">Ke periode ini</button>'}</div>`}</div>
      <div class="ok-baris">${seg("k", "Jenis ruang", KELOMPOK, S.k)}
        <span class="ok-isian"><label for="j0">Jam</label>${pil("j0", 6, 18, S.j0)}<label for="j1">sampai</label>${pil("j1", S.j0 + 1, 22, S.j1)}</span>
        <label class="ok-isian"><input type="checkbox" id="sabtu" ${S.sabtu ? "checked" : ""}>Sabtu dihitung</label>
        <label class="ok-isian"><input type="checkbox" id="libur" ${S.libur ? "checked" : ""}>Lewati libur nasional</label>
        ${berubah ? '<button type="button" class="tautan ok-isian" id="bawaan">Kembalikan ke bawaan</button>' : ""}</div>
      <p class="ok-dasar"><span class="ok-cetak">${esc(P.nama)}, ${sebutan()}</span>Tersedia untuk tiap ruang: ${angka((S.j1 - S.j0))} jam × ${angka(H.hari)} hari (Senin–${S.sabtu ? "Sabtu" : "Jumat"}${S.libur ? ", tanpa libur nasional" : ""}) = <b>${jam(H.sedia)} jam</b>. Dihitung ${rentang(b.dari, b.sampai)}${sebab ? ` ${sebab}` : ""}.
        Yang dihitung hanya pemakaian yang tercatat di Pesan Ruang.
        ${P.nanti ? "Periode ini belum berjalan, jadi angkanya dari pesanan dan jadwal yang sudah masuk." : ""}
        ${berjalan ? `<button type="button" class="tautan" id="penuh">${S.penuh ? "Hitung sampai hari ini saja" : "Hitung seluruh periode"}</button>` : ""}</p></section>`;
  }
  function bagianRingkas() {
    const n = H.nr, urut = [...H.R].sort(URUT.tinggi), atas = urut[0], bawah = urut[n - 1], tinggi = H.R.filter(KELAS.tinggi), rendah = H.R.filter(KELAS.rendah), semua = H.bersama[n], s = H.sibuk, b = H.lalu ? H.okupansi - H.lalu.h.okupansi : null, nama = (xs) => esc(U.ringkasRuang(xs.map((x) => x.ruang.kode)));
    return `<section class="ok-kartu ok-ringkas" aria-label="Ringkasan"><div class="ok-utama"><div class="angka">${persen(H.okupansi)}</div>
        <p><b>Rata-rata okupansi ${n} ${sebutan()}.</b> Terpakai ${jam(H.pakai)} dari ${jam(H.total)} jam yang tersedia.</p>
        ${b == null ? "" : `<p class="beda">${Math.abs(b) < 0.0005 ? "Sama dengan" : `${b > 0 ? "▲ Naik" : "▼ Turun"} ${angka(Math.abs(b * 100), 1)} poin dari`} ${esc(H.lalu.nama)} (${persen(H.lalu.h.okupansi)}).</p>`}</div>
      <dl class="ok-bukti">
        <div><dt>Semua ruang terpakai bersamaan</dt><dd><strong>${semua ? `${jam(semua)} jam` : "Tidak pernah"}</strong><span>${semua ? `${persen(semua / H.sedia)} dari jam yang dihitung.` : H.puncak.n ? `Paling banyak ${H.puncak.n} dari ${n} ruang sekaligus, ${hariTgl(H.puncak.t)} pukul ${pukul(H.puncak.m)}.` : "Belum ada pemakaian."}</span></dd></div>
        <div><dt>Jam tersibuk</dt><dd><strong>${s ? `${HARI[s.hari]} ${pukul(s.jam * 60)}` : "–"}</strong><span>${s ? `Rata-rata ${angka(s.okupansi * n, 1)} dari ${n} ruang terpakai, ${angka(n - s.okupansi * n, 1)} masih kosong.` : "Belum ada pemakaian."}</span></dd></div>
        <div><dt>Hampir penuh, ${S.tinggi}% ke atas</dt><dd><strong>${tinggi.length ? `${tinggi.length} dari ${n} ruang` : "Tidak ada"}</strong><span>${tinggi.length ? nama(tinggi) : `Tertinggi ${esc(atas.ruang.nama)}, ${persen(atas.okupansi)}.`}</span></dd></div>
        <div><dt>Di bawah ${S.rendah}%</dt><dd><strong>${rendah.length ? `${rendah.length} dari ${n} ruang` : "Tidak ada"}</strong><span>Terendah ${esc(bawah.ruang.nama)}, ${persen(bawah.okupansi)}.</span></dd></div></dl></section>`;
  }
  function barisRuang(x) {
    const isi = S.warna ? K.filter((k) => x.kat[k.i] > 0).map((k) => `<i style="width:${(x.kat[k.i] / H.sedia) * 100}%;--c:var(--k${k.i})"></i>`).join("") : x.pakai ? `<i style="width:${x.okupansi * 100}%;--c:var(--k0)"></i>` : "";
    return `<li><button type="button" data-ruang="${x.ruang.i}" aria-label="${esc(`${x.ruang.nama}, okupansi ${persen(x.okupansi)}${x.dominan < 0 ? "" : `, terutama ${K[x.dominan].nama}`}. Buka rincian`)}"><span class="nm">${esc(x.ruang.nama)}${x.ruang.kapasitas ? `<small>${x.ruang.kapasitas} kursi</small>` : ""}</span>
      <span class="tr">${isi}</span><span class="pc${KELAS.tinggi(x) ? " gawat" : ""}">${persen(x.okupansi)}</span>${dominan(x)}</button></li>`;
  }
  function bagianRuang() {
    const xs = tersaring(), n = (f) => H.R.filter(KELAS[f]).length, ada = K.filter((k) => H.kat[k.i] > 0);
    return `<section class="ok-kartu" id="bagRuang"><div class="ok-kepala"><div><h2>Okupansi per ruang</h2><p class="ok-ket">Satu baris penuh = ${jam(H.sedia)} jam. Yang berwarna terpakai, sisanya kosong. Klik ruang untuk rinciannya.</p></div>
        <div class="ok-baris ok-atur">${seg("urut", "Urutkan", [["tinggi", "Tertinggi"], ["rendah", "Terendah"], ["nama", "Urutan ruang"]], S.urut, "kecil")}
          ${seg("tampil", "Tampilkan", [["semua", `Semua ${H.nr}`], ["rendah", `Di bawah ${S.rendah}% (${n("rendah")})`], ["tinggi", `${S.tinggi}% ke atas (${n("tinggi")})`]], S.tampil, "kecil")}</div></div>
      <div class="ok-baris ok-atur"><label class="ok-isian"><input type="checkbox" id="warna" ${S.warna ? "checked" : ""}>Warnai menurut kegiatan</label>
        <label class="ok-isian">Batas rendah <input type="number" id="rendah" min="1" max="99" value="${S.rendah}">%</label><label class="ok-isian">Batas hampir penuh <input type="number" id="tinggi" min="2" max="100" value="${S.tinggi}">%</label></div>
      ${S.warna ? `<ul class="ok-legenda">${ada.map((k) => `<li>${titik(k.i)}${k.nama}</li>`).join("")}</ul>` : ""}
      ${xs.length ? `<div class="ok-per"><div class="ok-garis" aria-hidden="true"><div><b style="left:${S.rendah}%">batas rendah ${S.rendah}%</b><span style="left:${S.rendah}%"></span><b class="ujung" style="left:${S.tinggi}%">hampir penuh ${S.tinggi}%</b><span style="left:${S.tinggi}%"></span></div></div>
        <ul>${xs.map(barisRuang).join("")}</ul><div class="ok-sumbu" aria-hidden="true"><div><span>0%</span><span>25%</span><span>50%</span><span>75%</span><span>100%</span></div></div></div>`
        : `<p class="ok-kosong">${S.tampil === "tinggi" ? `Tidak ada ruang yang okupansinya ${S.tinggi}% ke atas pada periode ini.` : `Tidak ada ruang di bawah ${S.rendah}% pada periode ini.`}</p>`}</section>`;
  }
  function bagianWaktu() {
    const n = H.nr, tengah = Math.floor(n / 2); let sampaiTengah = 0; for (let i = 0; i <= tengah; i++) sampaiTengah += H.bersama[i];
    const jarang = n > 12 ? 3 : 1, bersama = [...H.bersama].map((m, i) => ({ v: m / H.sedia, kelas: i === n ? "semua" : "", tip: `${i === n ? `Semua ${n} ruang terpakai` : `${i} dari ${n} ruang terpakai`}|Lamanya|${jam(m)} jam|Bagian waktu|${persen(m / H.sedia)}`, atas: i === n ? persen(m / H.sedia) : "", bawah: i % jarang === 0 || i === n ? i : "" }));
    return `<div class="ok-dua"><section class="ok-kartu"><div class="ok-kepala"><div><h2>Kapan ruang ramai dipakai</h2><p class="ok-ket">Persentase ${sebutan()} yang terpakai tiap hari dan jam, rata-rata selama periode ini.</p></div></div>${tabelPanas(H, n, `Okupansi ${sebutan()} per hari dan jam, dalam persen`)}</section>
      <section class="ok-kartu"><div class="ok-kepala"><div><h2>Berapa ruang terpakai pada saat yang sama</h2><p class="ok-ket">Selama <b>${persen(sampaiTengah / H.sedia)}</b> waktu, paling sedikit ${n - tengah} dari ${n} ruang masih kosong.</p></div></div>${kolom(bersama, `Sebaran jumlah ${sebutan()} yang terpakai bersamaan`, { judulX: "Jumlah ruang yang terpakai bersamaan" })}</section></div>`;
  }
  function bagianTren() {
    const T = H.tren.filter((x) => x.sedia), butir = T.length && T[0].jam !== undefined ? "jam" : T.length > 1 && T.some((x) => x.dari !== x.sampai) ? "minggu" : "hari", puncak = T.reduce((a, x, i) => (x.pakai / x.sedia > (a < 0 ? 0 : T[a].pakai / T[a].sedia) + 1e-9 ? i : a), -1); let bulan = "";
    const isi = T.map((x, i) => { const v = x.pakai / x.sedia, nm = butir === "jam" ? `${pukul(x.jam * 60)}–${pukul(x.jam * 60 + 60)}` : rentang(x.dari, x.sampai); let bawah = "";
      if (butir === "jam") bawah = U.pad(x.jam); else if (butir === "hari") bawah = T.length > 8 ? Number(x.dari.slice(8)) : HARI[O.dow(x.dari)].slice(0, 3); else if (x.sampai.slice(0, 7) !== bulan) { bulan = x.sampai.slice(0, 7); bawah = U.BULAN[Number(bulan.slice(5)) - 1].slice(0, 3); }
      return { v, tip: `${nm}|Okupansi|${persen(v)}|Terpakai|${jam(x.pakai)} dari ${jam(x.sedia)} jam`, atas: i === puncak ? persen(v) : "", bawah }; });
    const ada = K.filter((k) => H.kat[k.i] > 0).sort((a, b) => H.kat[b.i] - H.kat[a.i]), besar = ada.length ? H.kat[ada[0].i] : 1;
    return `<div class="ok-dua"><section class="ok-kartu"><div class="ok-kepala"><div><h2>Perubahan dari waktu ke waktu</h2><p class="ok-ket">Okupansi rata-rata ${sebutan()} per ${butir}.</p></div></div>${isi.length ? kolom(isi, `Okupansi per ${butir}`, { kiri: butir === "minggu" }) : '<p class="ok-kosong">Tidak ada hari yang dihitung.</p>'}</section>
      <section class="ok-kartu"><div class="ok-kepala"><div><h2>Ruang dipakai untuk apa</h2><p class="ok-ket">Bagian dari ${jam(H.pakai)} jam yang terpakai.</p></div></div><ul class="ok-giat">${ada.map((k) => `<li><span class="n">${k.nama}</span><span class="b"><i style="width:${(H.kat[k.i] / besar) * 100}%;--c:var(--k${k.i})"></i></span><span class="j"><b>${angka((H.kat[k.i] / H.pakai) * 100, 1)}%</b> ${jam(H.kat[k.i])} jam</span></li>`).join("") || '<li><span class="n">Belum ada pemakaian.</span></li>'}</ul></section></div>
      <section class="ok-kartu"><div class="ok-kepala"><div><h2>Kegiatan yang paling lama memakai ruang</h2><p class="ok-ket">Kategori dikenali dari nama acaranya.${D.ubah ? " Bila keliru, ganti di sini; berlaku untuk semua periode." : ""}</p></div></div>${barisKegiatan(O.kegiatan(H.R), 8, true)}</section>`;
  }
  function bagianTabel() {
    const xs = tersaring(), lalu = H.lalu;
    return `<section class="ok-kartu"><div class="ok-kepala"><div><h2>Rincian per ruang</h2><p class="ok-ket">Urutan dan saringannya sama dengan grafik di atas. Kursi terisi = rata-rata peserta dibagi kapasitas, dari pesanan yang mencantumkan jumlah peserta.</p></div>
        <div class="ok-aksi"><button type="button" class="btn-mini primer" id="unduh">Unduh Excel</button><button type="button" class="btn-mini" id="cetak">Cetak / PDF</button><button type="button" class="btn-mini" id="salin">Salin tautan tampilan ini</button></div></div>
      <div class="ok-gulir"><table class="ok-tabel"><thead><tr><th>Ruang</th><th>Jenis</th><th class="a">Kapasitas</th><th class="a">Terpakai (jam)</th><th class="a">Kosong (jam)</th><th class="a">Okupansi</th>${lalu ? `<th class="a">Selisih poin dari ${esc(lalu.nama)}</th>` : ""}<th>Kegiatan utama</th><th>Jam tersibuk</th><th class="a">Kursi terisi</th></tr></thead>
      <tbody>${xs.map((x) => `<tr><td><button type="button" class="tautan" data-ruang="${x.ruang.i}">${esc(x.ruang.nama)}</button>${x.ruang.aktif ? "" : " (nonaktif)"}</td><td>${JENIS[x.ruang.kelompok]}</td><td class="a">${x.ruang.kapasitas ?? "–"}</td><td class="a">${jam(x.pakai)}</td><td class="a">${jam(H.sedia - x.pakai)}</td><td class="a"><b>${persen(x.okupansi)}</b></td>${lalu ? `<td class="a">${beda(x.beda)}</td>` : ""}<td>${dominan(x)}</td><td>${x.sibuk ? `${HARI[x.sibuk.hari]} ${pukul(x.sibuk.jam * 60)} (${persen(x.sibuk.okupansi)})` : "–"}</td><td class="a">${x.kursi == null ? "–" : `${angka(x.kursi * 100)}%`}</td></tr>`).join("") || `<tr><td colspan="${lalu ? 10 : 9}">Tidak ada ruang yang cocok dengan saringan.</td></tr>`}</tbody>
      ${S.tampil === "semua" ? `<tfoot><tr><td colspan="3">Rata-rata ${H.nr} ${sebutan()}</td><td class="a">${jam(H.pakai / H.nr)}</td><td class="a">${jam(H.sedia - H.pakai / H.nr)}</td><td class="a">${persen(H.okupansi)}</td>${lalu ? `<td class="a">${beda(H.okupansi - lalu.h.okupansi)}</td>` : ""}<td colspan="3"></td></tr></tfoot>` : ""}</table></div></section>`;
  }
  function gambar() {
    const aktif = document.activeElement, kunci = aktif && aktif.closest && aktif.closest("#isi") ? (aktif.id ? `#${aktif.id}` : ["p", "k", "urut", "tampil", "geser", "ruang"].map((d) => (aktif.dataset[d] !== undefined ? `[data-${d}="${aktif.dataset[d]}"]` : "")).find(Boolean)) : fokus;
    const isi = P.kosong ? `<section class="ok-pesan"><h2>Belum ada data untuk periode ini</h2><p>Data Pesan Ruang lengkap mulai ${tgl(D.data_mulai)}. Pilih periode sesudahnya.</p></section>`
      : !H.nr ? '<section class="ok-pesan"><h2>Tidak ada ruang dengan jenis ini</h2><p>Jenis ruang diatur admin Pesan Ruang di menu Kelola Ruang.</p></section>'
      : !H.sedia ? '<section class="ok-pesan"><h2>Tidak ada hari yang dihitung</h2><p>Periode ini hanya berisi hari yang tidak dihitung: Minggu, Sabtu bila dimatikan, atau libur nasional bila dilewati.</p></section>'
      : bagianRingkas() + bagianRuang() + bagianWaktu() + bagianTren() + bagianTabel();
    $("#isi").innerHTML = bagianAlat() + isi; fokus = null;
    const f = kunci && $(`#isi ${kunci}`); if (f) f.focus({ preventScroll: true });
  }

  /* ------------------------------------------------------------------ rincian satu ruang */
  let asal = null;
  function bukaRuang(i) {
    const x = H.R.find((r) => r.ruang.i === i); if (!x) return; asal = `[data-ruang="${i}"]`;
    const h1 = { ...H, sel: x.sel }, r = x.ruang;
    $("#modalJudul").textContent = `${r.nama}: okupansi ${persen(x.okupansi)}`;
    $("#modalIsi").innerHTML = `<p class="ok-ket">${{ kuliah: "Ruang kuliah", sidang: "Ruang sidang", lab: "Laboratorium", lainnya: "Ruang" }[r.kelompok]}${r.kapasitas ? `, ${r.kapasitas} kursi` : ""}. ${esc(P.nama)}, dihitung ${rentang(P.b.dari, P.b.sampai)}.</p>
      <div class="ok-angka4"><div><strong>${jam(x.pakai)} jam</strong>terpakai dari ${jam(H.sedia)} jam</div><div><strong>${angka(x.hari)} hari</strong>ada kegiatan, dari ${angka(H.hari)} hari</div><div><strong>${jam(H.hari ? x.pakai / H.hari : 0)} jam</strong>rata-rata sehari, dari ${jam(H.lama)} jam</div><div><strong>${x.peserta == null ? "–" : angka(x.peserta)}</strong>${x.peserta == null ? "jumlah peserta tidak diisi" : `peserta rata-rata${x.kursi == null ? "" : `, ${angka(x.kursi * 100)}% kursi`}`}</div></div>
      <h3 class="ok-sub">Kapan dipakai</h3>${tabelPanas(h1, 1, `Okupansi ${r.nama} per hari dan jam, dalam persen`)}
      <h3 class="ok-sub">Dipakai untuk apa</h3><ul class="ok-legenda">${K.filter((k) => x.kat[k.i] > 0).sort((a, b) => x.kat[b.i] - x.kat[a.i]).map((k) => `<li>${titik(k.i)}${k.nama} ${jam(x.kat[k.i])} jam (${angka((x.kat[k.i] / x.pakai) * 100)}%)</li>`).join("")}</ul>${barisKegiatan(O.kegiatan([x]), 10, false)}
      ${x.luar >= 1 ? `<p class="ok-ket">Di luar jam dan hari yang dihitung, ruang ini juga dipakai ${jam(x.luar)} jam. Itu tidak masuk persentase.</p>` : ""}`;
    $("#modalUtama").classList.add("buka"); document.body.classList.add("modal-open"); $("#modalUtama .close").focus({ preventScroll: true }); $("#modalUtama").scrollTop = 0;
  }
  function tutupModal() { if (!$("#modalUtama").classList.contains("buka")) return; $("#modalUtama").classList.remove("buka"); document.body.classList.remove("modal-open"); const f = asal && $(`#isi ${asal}`); if (f) f.focus({ preventScroll: true }); }

  /* ------------------------------------------------------------------ unduh Excel (penulis .xlsx yang sama dengan Simulasi Jadwal) */
  const muatXlsx = () => new Promise((ok, gagal) => { if (window.JadwalXlsx) { ok(); return; } const s = document.createElement("script"); s.src = `js/jadwal-xlsx.js${VERSI}`; s.onload = ok; s.onerror = () => gagal(new Error("Modul Excel gagal dimuat. Periksa koneksi lalu coba lagi.")); document.head.append(s); });
  async function unduh() {
    try {
      await muatXlsx();
      const t = (v) => ({ v, g: "tengah" }), sel = (v) => ({ v, g: "sel" }), kep = (xs) => xs.map((v) => ({ v, g: "kepala" })), b1 = (n) => Math.round(n * 10) / 10, pc = (n) => b1(n * 100), j = (m) => b1(m / 60), ada = K.filter((k) => H.kat[k.i] > 0), urut = [...H.R].sort(URUT[S.urut] || URUT.tinggi);
      const dasar = `${P.nama}, ${sebutan()}. Dihitung ${rentang(P.b.dari, P.b.sampai)}: ${S.j1 - S.j0} jam (${pukul(S.j0 * 60)}-${pukul(S.j1 * 60)}) x ${H.hari} hari (Senin-${S.sabtu ? "Sabtu" : "Jumat"}${S.libur ? ", tanpa libur nasional" : ""}) = ${j(H.sedia)} jam tersedia per ruang.`, atas = (judul) => [[{ v: judul, g: "judul" }], [{ v: dasar, g: "catatan" }], []];
      const lembar = [
        { nama: "Okupansi per ruang", lebar: [14, 14, 11, 12, 12, 12, 12, 24, 20, 12, ...ada.map(() => 13)], beku: "B5", baris: [...atas("Okupansi ruang, Departemen Teknik Geodesi FT UGM"), kep(["Ruang", "Jenis", "Kapasitas", "Terpakai (jam)", "Tersedia (jam)", "Okupansi (%)", H.lalu ? `Selisih poin dari ${H.lalu.nama}` : "Selisih poin", "Kegiatan utama", "Jam tersibuk", "Kursi terisi (%)", ...ada.map((k) => `${k.nama} (jam)`)]),
          ...urut.map((x) => [{ v: x.ruang.nama, g: "ruang" }, t(JENIS[x.ruang.kelompok]), t(x.ruang.kapasitas), t(j(x.pakai)), t(j(H.sedia)), t(pc(x.okupansi)), t(x.beda == null ? "" : pc(x.beda)), sel(x.dominan < 0 ? "Tidak dipakai" : K[x.dominan].nama), sel(x.sibuk ? `${HARI[x.sibuk.hari]} ${pukul(x.sibuk.jam * 60)}` : ""), t(x.kursi == null ? "" : pc(x.kursi)), ...ada.map((k) => t(j(x.kat[k.i])))]),
          [{ v: "Rata-rata", g: "ruang" }, t(""), t(""), t(j(H.pakai / H.nr)), t(j(H.sedia)), t(pc(H.okupansi)), t(H.lalu ? pc(H.okupansi - H.lalu.h.okupansi) : ""), sel(""), sel(""), t(""), ...ada.map((k) => t(j(H.kat[k.i] / H.nr)))]] },
        { nama: "Hari x jam", lebar: [12, ...Array(H.nj).fill(8)], baris: [...atas(`Persentase ${sebutan()} yang terpakai per hari dan jam`), kep(["Hari", ...[...Array(H.nj).keys()].map((i) => pukul((H.j0 + i) * 60))]), ...[1, 2, 3, 4, 5, 6].filter((w) => w < 6 || S.sabtu).map((w) => [{ v: HARI[w], g: "ruang" }, ...[...Array(H.nj).keys()].map((i) => { const c = (w - 1) * H.nj + i; return t(H.sediaSel[c] ? pc(H.sel[c] / H.sediaSel[c] / H.nr) : ""); })])] },
        { nama: "Ruang bersamaan", lebar: [26, 14, 16], baris: [...atas("Berapa ruang terpakai pada saat yang sama"), kep(["Jumlah ruang terpakai", "Lamanya (jam)", "Bagian waktu (%)"]), ...[...H.bersama].map((m, i) => [t(i), t(j(m)), t(pc(m / H.sedia))])] },
        { nama: "Kegiatan", lebar: [70, 24, 11, 10, 40], beku: "A5", baris: [...atas("Kegiatan yang memakai ruang, terlama lebih dulu"), kep(["Kegiatan", "Kategori", "Jam", "Kali", "Ruang"]), ...O.kegiatan(H.R).map((g) => [sel(X.acara[g.a]), sel(K[g.k].nama), t(j(g.menit)), t(g.kali), sel(U.ringkasRuang(g.ruang))])] }];
      const a = document.createElement("a"); a.href = URL.createObjectURL(window.JadwalXlsx.buat(lembar)); a.download = `Okupansi Ruang ${P.nama}.xlsx`.replace(/[\\/:*?"<>|]/g, "-"); document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 4000);
    } catch (e) { toast(galat(e), "bad"); }
  }

  /* ------------------------------------------------------------------ tooltip: "judul|nama|nilai|nama|nilai…" */
  const tip = $("#tip");
  function isiTip(el) {
    if (el.dataset.ruang !== undefined) { const x = H.R.find((r) => r.ruang.i === Number(el.dataset.ruang)); if (!x) return "";
      return `<div class="tt-judul">${esc(x.ruang.nama)}: ${persen(x.okupansi)}</div><table>${K.filter((k) => x.kat[k.i] > 0).sort((a, b) => x.kat[b.i] - x.kat[a.i]).map((k) => `<tr><td>${titik(k.i)}${k.nama}</td><td>${jam(x.kat[k.i])} jam</td></tr>`).join("")}<tr><td>Kosong</td><td>${jam(H.sedia - x.pakai)} jam</td></tr></table>`; }
    const [judul, ...xs] = el.dataset.tip.split("|"); let t = ""; for (let i = 0; i < xs.length; i += 2) t += `<tr><td>${esc(xs[i])}</td><td><b>${esc(xs[i + 1])}</b></td></tr>`;
    return `<div class="tt-judul">${esc(judul)}</div>${t ? `<table>${t}</table>` : ""}`;
  }
  function pasangTip(akar) {
    akar.addEventListener("pointermove", (e) => {
      const el = e.target.closest("[data-tip], .ok-per [data-ruang]"); if (!el) { tip.hidden = true; return; }
      if (tip._el !== el || tip.hidden) { tip.innerHTML = isiTip(el); tip._el = el; tip.hidden = false; }
      const r = tip.getBoundingClientRect(); tip.style.left = `${Math.max(8, Math.min(e.clientX + 14, innerWidth - r.width - 8))}px`; tip.style.top = `${e.clientY + 18 + r.height > innerHeight ? Math.max(8, e.clientY - r.height - 12) : e.clientY + 18}px`;
    });
    akar.addEventListener("pointerleave", () => { tip.hidden = true; });
  }

  /* ------------------------------------------------------------------ kendali */
  const atur = (x) => { Object.assign(S, x); tip.hidden = true; return perbarui(); };
  function pasangKontrol(sesi) {
    const isi = $("#isi"), modal = $("#modalUtama"); pasangTip(isi); pasangTip(modal);
    isi.addEventListener("click", (e) => {
      const b = e.target.closest("button"); if (!b) return; const d = b.dataset;
      if (d.p === "bebas") atur({ p: "bebas", dari: P.b.dari, sampai: P.b.sampai, penuh: 0 }); else if (d.p) atur({ p: d.p, t: S.p === "bebas" ? S.sampai > D.hari_ini && S.dari <= D.hari_ini ? D.hari_ini : S.sampai : S.t, penuh: 0 });
      else if (d.geser) atur({ t: d.geser === "0" ? D.hari_ini : O.geser(S.p, S.t, Number(d.geser)), penuh: 0 });
      else if (d.k) atur({ k: d.k }); else if (d.urut) atur({ urut: d.urut }); else if (d.tampil) atur({ tampil: d.tampil }); else if (d.ruang) { tip.hidden = true; bukaRuang(Number(d.ruang)); }
      else if (b.id === "penuh") atur({ penuh: S.penuh ? 0 : 1 }); else if (b.id === "bawaan") atur({ j0: 7, j1: 19, sabtu: 1, libur: 0, penuh: 0, rendah: 50, tinggi: 95 });
      else if (b.id === "unduh") unduh(); else if (b.id === "cetak") window.print();
      else if (b.id === "salin") navigator.clipboard.writeText(location.href).then(() => toast("Tautan disalin. Yang membukanya perlu akses Okupansi Ruang.", "ok"), () => toast("Tautan tidak bisa disalin otomatis. Salin dari bilah alamat.", "bad"));
    });
    isi.addEventListener("change", (e) => {
      const el = e.target, id = el.id, n = Number(el.value);
      if (id === "j0") atur({ j0: n, j1: Math.max(S.j1, n + 1) }); else if (id === "j1") atur({ j1: n });
      else if (id === "sabtu" || id === "libur" || id === "warna") atur({ [id]: el.checked ? 1 : 0 });
      else if (id === "rendah") atur({ rendah: Math.min(S.tinggi - 1, Math.max(1, Math.round(n) || 50)) }); else if (id === "tinggi") atur({ tinggi: Math.max(S.rendah + 1, Math.min(100, Math.round(n) || 95)) });
      else if (id === "dDari" || id === "dSampai") {
        const dari = $("#dDari").value, sampai = $("#dSampai").value; if (!dari || !sampai) return;
        if (sampai < dari) { toast("Tanggal akhir lebih awal dari tanggal mulai.", "bad"); return; } if (Date.parse(sampai) - Date.parse(dari) > 399 * 864e5) { toast("Rentang paling panjang 400 hari.", "bad"); return; }
        atur({ dari, sampai });
      } else if (el.dataset.acara !== undefined) ubahKategori(el);
    });
    modal.addEventListener("change", (e) => { if (e.target.dataset.acara !== undefined) ubahKategori(e.target); });
    modal.addEventListener("click", (e) => { if (e.target === modal || e.target.closest("[data-tutup]")) tutupModal(); });
    document.addEventListener("keydown", (e) => { if (e.key === "Escape") { tip.hidden = true; tutupModal(); } });
    const menu = $("#userDropdown"), pemicu = $("#userTrigger");
    pemicu.addEventListener("click", (e) => { e.stopPropagation(); menu.hidden = !menu.hidden; pemicu.setAttribute("aria-expanded", String(!menu.hidden)); });
    document.addEventListener("click", (e) => { if (!menu.hidden && !menu.contains(e.target)) { menu.hidden = true; pemicu.setAttribute("aria-expanded", "false"); } });
    $("#btnLogout").addEventListener("click", async () => { await MyDTGD.keluar(); location.href = "../"; });
    window.addEventListener("hashchange", () => { bacaAlamat(); perbarui(); });
    return sesi;
  }
  async function ubahKategori(el) {
    const a = Number(el.dataset.acara), nama = X.acara[a], terbuka = $("#modalUtama").classList.contains("buka") && asal;
    try {
      await U.rpc("okupansi_kategori_simpan", { p_acara: nama, p_kategori: el.value }); D.kategori[O.kunci(nama)] = el.value; X = O.siapkan(D);
      toast(`Kategori disimpan: ${K.find((k) => k.id === el.value).nama}.`, "ok"); await perbarui(); if (terbuka) bukaRuang(Number(/\d+/.exec(asal)[0]));
    } catch (e) { toast(galat(e), "bad"); gambar(); }
  }

  /* ------------------------------------------------------------------ mulai */
  const layarPesan = (judul, teks) => { $("#isi").innerHTML = `<div class="ok-pesan"><h2>${esc(judul)}</h2><p>${esc(teks)}</p><a class="btn-mini primer" href="./">Kembali ke Agenda Ruang</a></div>`; };
  function profil(sesi) {
    const u = sesi.user, meta = u.user_metadata || {}, nama = (D && D.nama) || meta.full_name || u.email, url = meta.avatar_url || meta.picture, av = $("#userAvatar");
    $("#userMenu").hidden = false; $("#userName").textContent = nama.split(" ")[0]; $("#userFull").textContent = nama; $("#userEmail").textContent = u.email;
    if (url && /^https:\/\//.test(url)) av.style.backgroundImage = `url("${url.replace(/"/g, "")}")`; else av.textContent = nama.split(/\s+/).slice(0, 2).map((x) => x[0]).join("").toUpperCase();
    if (D) { $("#userRoles").innerHTML = `<span class="badge gold">${D.ubah ? "Admin Okupansi Ruang" : "Hanya melihat"}</span>`; $("#btnJadwal").hidden = !D.jadwal; }
  }
  async function mulai() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD || !MyDTGD.db) { layarPesan("Halaman tidak termuat lengkap", "Periksa koneksi internet lalu muat ulang halaman."); return; }
    const sesi = pasangKontrol(await MyDTGD.wajibMasuk()); profil(sesi); bacaAlamat();
    U.libur().then((d) => { libur = d || {}; if (S.libur && X) perbarui(); });
    try { await perbarui(); profil(sesi); } catch (e) {
      if (e.code === "42501") layarPesan("Halaman ini khusus pimpinan dan admin", `Akun ${sesi.user.email} tidak memiliki akses Okupansi Ruang. Superadmin dapat menambahkannya di Pengguna & Akses.`); else layarPesan("Okupansi Ruang belum bisa dibuka", galat(e));
    }
    MyDTGD.db.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.href = "../"; });
  }
  if (document.readyState === "complete") mulai(); else document.addEventListener("DOMContentLoaded", mulai);
})();
