/* ==========================================================================
   Simulasi Jadwal — tab ujian: papan UTS/UAS (seret & letakkan)
   --------------------------------------------------------------------------
   Baris = tanggal selama dua minggu ujian, kolom = sesi. Satu kotak = satu mata kuliah; semua kelasnya ujian serentak.
   Aturan: satu angkatan tidak boleh punya dua ujian di sesi yang sama (bentrok) dan sebaiknya paling banyak 2 ujian sehari
   (perhatian). Ujian MK yang mungkin diulang semester atas juga diperhatikan. Tingkat tiap aturan diatur di Aturan jadwal.
   Tanggal merah dari kalender semester tidak bisa dipakai. Ruang diusulkan otomatis lalu bisa diganti.
   ========================================================================== */
(function () {
  "use strict";
  const J = window.Jadwal, A = window.JadwalAturan, U = window.PR;
  const { esc, iso, dariIso, tambahHari } = U, { $, $$ } = J;
  const T = { pilih: null, masalah: false, sorot: "", kohor: "", urung: [], ulang: [], simId: null };
  let sim = null, K = null, unit = null, aturan = null, geser = null, el = {};

  const bisaUbah = () => J.ubah && !sim.final;
  const jam = (s) => `${s[0].replace(":", ".")}–${s[1].replace(":", ".")}`;
  const kelasUnit = (u) => (u.m.program === "S1" || u.m.program === "IUP" ? u.kelas.map((k) => `${u.m.ke || ""}${k.label}`).join(", ") : J.PROGRAM[u.m.program] + (u.kelas.length > 1 ? ` (${u.kelas.map((k) => k.label).join(", ")})` : ""));
  J.kelasUnit = kelasUnit;
  const daya = (r) => { const x = K.ruang.get(r); return !x || x.kapasitas == null ? Infinity : Math.floor((x.kapasitas * aturan.isi) / 100); };
  const namaRuangs = (rs) => { const d = rs.filter((r) => r[0] === "D").map((r) => r.slice(2)); return [U.ringkasRuang(d), ...rs.filter((r) => r[0] !== "D").map((r) => A.namaRuang(K, r))].filter(Boolean).join(", "); };
  const tersorot = (u) => !T.sorot || `${u.judul} ${u.m.kode} ${kelasUnit(u)} ${J.kodeDosen(u.dosen)}`.toLowerCase().includes(T.sorot);
  const tanggal = () => { const xs = []; for (let d = dariIso(aturan.mulai); iso(d) <= aturan.selesai; d = tambahHari(d, 1)) { const w = d.getDay(); if (w !== 0 && (w !== 6 || aturan.sabtu || [...sim.uji.values()].some((p) => p.t === iso(d)))) xs.push(iso(d)); } return xs; };
  const terpakai = (t, i, kecuali) => { const m = new Map(); sim.uji.forEach((p, id) => { if (id !== kecuali && p.t === t && p.i === i && unit.has(id)) p.r.forEach((r) => { if (!(K.ruang.get(r) || {}).bebas) m.set(r, unit.get(id)); }); }); return m; };

  /** Ruang usulan: ruang kuliah tiap kelas bila kosong dan cukup; bila tidak, ruang kuliah departemen terkecil yang cukup; terakhir gabungan ruang terbesar. */
  function usulRuang(u, t, i) {
    const isi = terpakai(t, i, u.id), kosong = (r) => !isi.has(r), cukup = (rs) => rs.reduce((n, r) => n + daya(r), 0) >= u.kuota;
    const kuliah = J.D.simulasi.find((s) => s.jenis === "kuliah" && s.final) || J.sim("kuliah");
    if (kuliah) {
      const rs = [...new Set(u.kelas.map((k) => k.pola.map((_, n) => (kuliah.pos.get(`${k.id}:${n + 1}`) || {}).r).find(Boolean)))];
      if (rs.every((r) => r && kosong(r)) && cukup(rs)) return rs;
    }
    const dep = [...K.ruang.values()].filter((r) => r.kelompok === "kuliah" && r.aktif && kosong(r.kunci)).sort((a, b) => a.kapasitas - b.kapasitas), ambil = [];
    const sendiri = dep.find((r) => daya(r.kunci) >= u.kuota && u.kelas.length === 1); if (sendiri) return [sendiri.kunci];
    for (const k of [...u.kelas].sort((a, b) => b.kuota - a.kuota)) { const r = dep.find((x) => !ambil.includes(x.kunci) && daya(x.kunci) >= k.kuota); if (r) ambil.push(r.kunci); }
    if (ambil.length === u.kelas.length) return ambil;
    const besar = []; for (const r of dep.slice().reverse()) { besar.push(r.kunci); if (cukup(besar)) return besar; }
    return [];
  }

  /** Nilai satu sel untuk satu ujian (J.nilai; 0 = tanggal tidak bisa dipakai). Ruang tidak ikut dinilai karena dipilihkan setelah ujiannya diletakkan. */
  const SOAL_RUANG = new Set(["ruang", "kapasitas", "tanparuang"]);
  function nilaiSel(u, t, i) {
    if (!A.tanggalBoleh(aturan, t)) return { n: 0, alasan: "Hari libur atau di luar masa ujian." };
    const c = A.cekUjian(K, unit, sim.uji, aturan, u.id, { t, i, r: [] }, sim.izinSet);
    ["keras", "lunak", "imbauan"].forEach((x) => { c[x] = c[x].filter((m) => !SOAL_RUANG.has(m.jenis)); });
    const n = J.nilai(c), xs = [[], c.keras, c.lunak, c.imbauan, []][n];
    return { n, alasan: xs.length ? `${xs[0].teks}${xs.length > 1 ? ` (+${xs.length - 1})` : ""}` : "" };
  }

  /* ------------------------------------------------------------------ gambar */
  function htmlKotak(u, p, tambahan = "") {
    const t = sim.hasil.perUnit.get(u.id);
    return `<div class="blok ${J.kelasWarna(u.m)} ${tambahan}${t && t.keras ? " keras" : t && t.lunak && p ? " lunak" : t && t.imbauan && p ? " imbau" : ""}${p && p.k ? " terkunci" : ""}${T.pilih === u.id ? " pilih" : ""}${tersorot(u) ? "" : " redup"}" data-k="${u.id}" role="button" tabindex="0"><b>${esc(u.judul)}</b><span>${esc(kelasUnit(u))}, ${u.kuota} peserta</span>${p ? `<span class="rg${p.r.length ? "" : " kosong"}">${p.r.length ? esc(namaRuangs(p.r)) : "Belum ada ruang"}</span>` : ""}</div>`;
  }
  function gambarPapan() {
    const ts = tanggal(), libur = new Map(J.D.semester.libur.map((l) => [l.t, l.k])), sesi = aturan.sesi;
    let html = `<div class="uj-kepala"><div>Tanggal</div>${sesi.map((s, i) => `<div>Sesi ${i + 1}<small>${jam(s)}</small></div>`).join("")}</div>`, minggu = 0;
    ts.forEach((t, n) => {
      if (n === 0 || dariIso(t).getDay() < dariIso(ts[n - 1]).getDay()) html += `<div class="uj-minggu">Minggu ${++minggu}</div>`;
      const mati = !A.tanggalBoleh(aturan, t);
      html += `<div class="uj-baris${mati ? " libur" : ""}" data-t="${t}"><div class="uj-tgl"><b>${U.HARI[dariIso(t).getDay()]}</b><small>${esc(libur.get(t) || U.tglPendek(dariIso(t)))}</small></div>${sesi.map((_, i) => `<div class="uj-sel" data-t="${t}" data-i="${i + 1}">${[...sim.uji].filter(([id, p]) => p.t === t && p.i === i + 1 && unit.has(id)).map(([id, p]) => [unit.get(id), p]).sort((a, b) => urut(a[0], b[0])).map(([u, p]) => htmlKotak(u, p)).join("")}</div>`).join("")}</div>`;
    });
    const luar = [...sim.uji].filter(([id, p]) => unit.has(id) && (!ts.includes(p.t) || p.i > sesi.length));
    if (luar.length) html += `<div class="uj-minggu">Di luar tanggal atau sesi yang tersedia</div><div class="uj-baris"><div class="uj-tgl"><b>Perlu dipindah</b></div><div style="grid-column:2 / -1" class="uj-sel">${luar.map(([id, p]) => htmlKotak(unit.get(id), p)).join("")}</div></div>`;
    el.papan.style.setProperty("--sesi", sesi.length);
    el.papan.innerHTML = html;
    if (bisaPindah(T.pilih)) warnai(T.pilih);
  }
  const bisaPindah = (id) => !!id && bisaUbah() && unit.has(id) && !(sim.uji.get(id) || {}).k;
  const urut = (a, b) => A.PROGRAM.indexOf(a.m.program) - A.PROGRAM.indexOf(b.m.program) || (a.m.ke || 99) - (b.m.ke || 99) || (a.judul < b.judul ? -1 : 1);
  function gambarLaci() {
    const sisa = [...unit.values()].filter((u) => !sim.uji.has(u.id)).sort(urut), kohor = [...new Map(sisa.map((u) => [u.kohor, u.m]))], xs = sisa.filter((u) => (!T.kohor || u.kohor === T.kohor) && tersorot(u)), tanpa = J.D.mk.filter((m) => !m.ujian);
    el.laci.innerHTML = `<h3>Belum dijadwalkan <span>${sisa.length}</span></h3>${bisaUbah() ? J.tombolSusun(sisa.length) : ""}
      ${sisa.length ? `<select id="laciKohor" aria-label="Saring angkatan"><option value="">Semua angkatan</option>${kohor.map(([k, m]) => `<option value="${esc(k)}"${k === T.kohor ? " selected" : ""}>${esc(A.namaAngkatan(m))} (${sisa.filter((u) => u.kohor === k).length})</option>`).join("")}</select>` : ""}
      <div class="laci-isi">${xs.map((u) => htmlKotak(u, null, "di-laci")).join("") || `<p class="muted">${sisa.length ? "Tidak ada yang cocok dengan saringan." : "Semua ujian sudah ada di papan."}</p>`}</div>
      ${tanpa.length ? `<details class="kecil"><summary>${tanpa.length} MK tanpa ujian</summary><p class="muted">${esc(tanpa.map((m) => m.nama).join(", "))}. Ubah lewat Atur mata kuliah.</p></details>` : ""}
      ${bisaUbah() ? '<p class="laci-kaki">Seret kotak ke tanggal dan sesi. Lepas di sini untuk mengembalikannya.</p>' : ""}`;
  }
  function gambarMasalah() {
    J.isiTombolMasalah(el.tombolMasalah, sim.hasil, T.masalah); el.masalah.hidden = !T.masalah;
    if (T.masalah) el.masalah.innerHTML = J.htmlMasalah(sim);
  }
  function gambarBar() {
    const u = T.pilih && unit.get(T.pilih);
    if (!u) { el.bar.hidden = true; T.pilih = null; document.body.classList.remove("jd-ada-bar"); return; }
    const p = sim.uji.get(u.id), ubah = bisaUbah(), ms = J.masalahKotak(sim.hasil, u.id);
    let atur = "", ruang = "";
    if (p) {
      const isi = terpakai(p.t, p.i, u.id), total = p.r.reduce((n, r) => n + daya(r), 0), mati = !ubah || p.k ? "disabled" : "";
      atur = `<label>Tanggal<select data-atur="t" ${mati}>${tanggal().map((t) => `<option value="${t}"${t === p.t ? " selected" : ""} ${A.tanggalBoleh(aturan, t) ? "" : "disabled"}>${esc(J.hariTgl(t))}</option>`).join("")}</select></label>
        <label>Sesi<select data-atur="i" ${mati}>${aturan.sesi.map((s, i) => `<option value="${i + 1}"${i + 1 === p.i ? " selected" : ""}>${jam(s)}</option>`).join("")}</select></label>`;
      const rs = [...K.ruang.values()].filter((r) => p.r.includes(r.kunci) || (r.aktif && (["kuliah", "lab"].includes(r.kelompok) || (r.luar && !/lapangan/i.test(r.nama)))));
      ruang = `<div class="uj-ruang" role="group" aria-label="Ruang ujian">${rs.map((r) => { const x = isi.get(r.kunci); return `<label class="${x ? "pakai" : ""}" title="${x ? `Dipakai ujian ${esc(x.judul)}` : "Kosong"}"><input type="checkbox" data-ruang="${esc(r.kunci)}" ${p.r.includes(r.kunci) ? "checked" : ""} ${mati}>${esc(r.nama)}${r.kapasitas ? ` <small>${daya(r.kunci)}</small>` : ""}</label>`; }).join("")}
        <span class="uj-daya ${total >= u.kuota ? "ok" : "bad"}">${total === Infinity ? "Kapasitas ruang luar belum diketahui" : `${total} kursi untuk ${u.kuota} peserta`}</span>${mati ? "" : '<button type="button" class="btn-mini" data-aksi="usul">Pilihkan ruang</button>'}</div>`;
    }
    el.bar.innerHTML = `<div class="bar-isi"><div class="bar-nama"><i class="contoh ${J.kelasWarna(u.m)}"></i><div><strong>${esc(u.judul)}</strong><small>${esc(kelasUnit(u))}, ${u.kuota} peserta, ${esc(u.dosen.length ? J.kodeDosen(u.dosen) : "belum ada dosen")}</small></div></div>
      ${ubah && !p ? '<p class="bar-petunjuk">Klik sel hijau di papan untuk meletakkannya, atau seret kotaknya.</p>' : ""}<div class="bar-atur">${atur}</div>
      <div class="bar-aksi">${ubah && p ? `<button type="button" class="btn-mini" data-aksi="kunci" aria-pressed="${!!p.k}">${p.k ? "Buka kunci" : "Kunci"}</button>${p.k ? "" : '<button type="button" class="btn-mini" data-aksi="lepas">Keluarkan dari papan</button>'}` : ""}${ubah ? '<button type="button" class="btn-mini" data-aksi="tanpa">Tidak diujikan</button>' : ""}<button type="button" class="btn-mini" data-aksi="mk">Atur mata kuliah</button><button type="button" class="btn-hapus" data-aksi="tutup" aria-label="Tutup">&times;</button></div></div>${ruang}
      ${ms.length ? `<ul class="bar-masalah">${ms.slice(0, 3).map((m) => `<li class="${J.kelasMasalah(m)}">${esc(m.teks)}</li>`).join("")}</ul>` : ""}`;
    el.bar.hidden = false; document.body.classList.add("jd-ada-bar");
  }
  function gambarSemua() {
    const x = el.gulir.scrollLeft, y = el.gulir.scrollTop;
    gambarPapan(); gambarLaci(); gambarBar(); gambarMasalah();
    if (bisaUbah()) { $("#btnUrung").disabled = !T.urung.length; $("#btnUlang").disabled = !T.ulang.length; }
    el.gulir.scrollLeft = x; el.gulir.scrollTop = y;
  }

  /* ------------------------------------------------------------------ ubah */
  function terapkan(perubahan, { catat = true } = {}) {
    const balik = perubahan.map(([k]) => [k, sim.uji.get(k) || null]);
    perubahan.forEach(([k, p]) => { if (p) sim.uji.set(k, p); else sim.uji.delete(k); });
    if (catat) { T.urung.push([balik, perubahan]); T.ulang = []; }
    J.hitungUlang(sim); J.Antre.catat(sim, perubahan.map(([k]) => k)); J.segarkanLangkah(); gambarSemua();
  }
  const balikkan = (dari, ke, i) => { const x = dari.pop(); if (!x) return; ke.push(x); terapkan(x[i].filter(([k]) => unit.has(k)), { catat: false }); };
  async function letakkan(u, t, i) {
    const lama = sim.uji.get(u.id); if (lama && lama.t === t && lama.i === i) return;
    const v = nilaiSel(u, t, i); if (!v.n) { J.toast(v.alasan, "bad"); return; }
    if (v.n === 1) {
      const r = await J.swal({ icon: "warning", title: "Bentrok", text: v.alasan, showCancelButton: true, confirmButtonText: "Tetap letakkan", confirmButtonColor: "#b45309", footer: "Yang tetap diletakkan ditandai merah dan harus beres sebelum simulasi difinalkan." });
      if (!r.isConfirmed) return;
    }
    const isi = terpakai(t, i, u.id), r = lama && lama.r.length && lama.r.every((x) => !isi.has(x)) ? lama.r : usulRuang(u, t, i);
    terapkan([[u.id, { t, i, r, k: false }]]);
  }
  function warnai(id) { const u = unit.get(id); $$(".uj-baris .uj-sel[data-t]", el.papan).forEach((s) => { const n = nilaiSel(u, s.dataset.t, Number(s.dataset.i)).n; s.classList.remove("boleh", "imbau", "hati", "larang"); s.classList.add(J.NILAI[n]); }); el.papan.classList.add("memilih"); }
  function bersihkan() { el.papan.classList.remove("memilih"); $$(".uj-sel", el.papan).forEach((s) => s.classList.remove("boleh", "imbau", "hati", "larang", "sasar")); }

  /* ------------------------------------------------------------------ dialog sesi dan batas ujian (per simulasi; tingkat aturannya di jadwal-atur.js) */
  function aturSesi() {
    const p = JSON.parse(JSON.stringify(sim.pengaturan)), nama = J.JENIS[sim.jenis];
    const w = J.modal(`Sesi dan batas ${nama}`, `<form id="fSesi" class="jd-form" novalidate><fieldset><legend>Jam sesi</legend><div id="sesiIsi"></div><button type="button" class="btn-mini" id="sesiTambah">Tambah sesi</button></fieldset>
      <div class="jd-baris-form"><div class="form-group"><label for="ujMaks">Ujian per hari untuk satu angkatan</label><input type="number" id="ujMaks" min="1" max="8" value="${p.maks}"><span class="form-hint">Lebih dari ini diberi tanda perhatian.</span></div>
      <div class="form-group"><label for="ujIsi">Kursi yang dipakai (persen kapasitas)</label><input type="number" id="ujIsi" min="10" max="100" value="${p.isi}"><span class="form-hint">100 berarti penuh. Isi 50 bila duduk berselang satu kursi.</span></div></div>
      <label class="cek"><input type="checkbox" id="ujSabtu" ${p.sabtu ? "checked" : ""}> Sabtu boleh dipakai ujian</label>
      <div class="jd-kaki-form"><button type="button" class="btn-mini" data-tutup>Batal</button><button type="submit" class="btn-mini primer besar">Simpan</button></div></form>`, { sempit: true });
    const baca = () => { p.sesi = $$("#sesiIsi > div", w).map((d) => $$("input", d).map((x) => x.value)); };
    const gambar = () => { $("#sesiIsi", w).innerHTML = p.sesi.map((s, i) => `<div class="waktu-row" style="margin-bottom:8px"><b style="width:56px">Sesi ${i + 1}</b><input type="time" step="300" value="${s[0]}" aria-label="Mulai sesi ${i + 1}"><span>sampai</span><input type="time" step="300" value="${s[1]}" aria-label="Selesai sesi ${i + 1}">${p.sesi.length > 1 ? `<button type="button" class="btn-hapus" data-x="${i}" aria-label="Hapus sesi ${i + 1}">&times;</button>` : ""}</div>`).join(""); };
    gambar();
    w.addEventListener("click", (e) => { const x = e.target.closest("[data-x]"); if (x) { baca(); p.sesi.splice(Number(x.dataset.x), 1); gambar(); } else if (e.target.id === "sesiTambah") { baca(); const a = p.sesi[p.sesi.length - 1][1], m = Math.min(U.menit(a) + 15, 1260), f = (n) => `${U.pad(Math.floor(n / 60))}:${U.pad(n % 60)}`; p.sesi.push([f(m), f(m + 120)]); gambar(); } });
    $("#fSesi", w).addEventListener("submit", async (e) => {
      e.preventDefault(); baca();
      const h = { sesi: p.sesi, maks: Number($("#ujMaks", w).value), isi: Number($("#ujIsi", w).value), sabtu: $("#ujSabtu", w).checked };
      await J.Antre.tuntas();
      if (await J.panggil("jd_ubah_simulasi", { p_id: sim.id, p: { pengaturan: h } }, `Sesi dan batas ${nama} disimpan.`)) { J.tutupModal(); await J.muat(); }
    });
  }

  J.halaman.ujian = (root, jenis) => {
    sim = J.sim(jenis); K = J.K; unit = J.unit;
    const nama = J.JENIS[jenis];
    if (!unit.size) { root.innerHTML = `<div class="jd-pesan"><h2>Belum ada mata kuliah untuk diujikan</h2><p>Mata kuliah ujian diambil dari daftar di Simulasi Jadwal Mata Kuliah. Impor dulu dari SIPORTO di sana.</p><button type="button" class="btn-mini primer besar" id="keMk">Buka daftar mata kuliah</button></div>`; $("#keMk").addEventListener("click", () => J.ke({ tab: "kuliah", langkah: "mk" })); return; }
    if (!sim) { root.innerHTML = `<div class="jd-pesan"><h2>Belum ada simulasi ${nama}</h2><p>${esc(J.tgl(jenis === "uts" ? J.D.semester.uts_mulai : J.D.semester.uas_mulai))} sampai ${esc(J.tgl(jenis === "uts" ? J.D.semester.uts_selesai : J.D.semester.uas_selesai))}, ${unit.size} mata kuliah. Tanggalnya diatur di Kalender semester.</p>${J.ubah ? `<button type="button" class="btn-mini primer besar" data-sim="baru">Buat simulasi ${nama}</button>${J.semesterLain().length ? ' <button type="button" class="btn-mini besar" id="btnAmbil">Ambil dari semester lain</button>' : ""}` : ""}</div>`; if ($("#btnAmbil")) $("#btnAmbil").addEventListener("click", () => J.halaman.ambil(jenis)); return; }
    aturan = J.aturanUjian(sim);
    if (T.simId !== sim.id || T.data !== J.D) { T.urung = []; T.ulang = []; T.pilih = T.simId === sim.id && unit.has(T.pilih) ? T.pilih : null; T.simId = sim.id; T.data = J.D; }
    root.innerHTML = `${J.htmlSimulasi(jenis)}
      <div class="jd-alat papan-alat"><input type="search" id="sorot" placeholder="Sorot mata kuliah atau dosen" value="${esc(T.sorot)}" aria-label="Sorot mata kuliah atau dosen">
        ${bisaUbah() ? '<button type="button" class="btn-mini" id="btnSesi">Sesi dan batas ujian</button>' : ""}</div>
      <section class="jd-masalah" id="panelMasalah" aria-label="Daftar masalah" hidden></section>
      <div class="jd-papan"><aside class="jd-laci" id="laci" aria-label="Belum dijadwalkan"></aside><div class="jd-gulir" id="gulir" tabindex="-1"><div class="uj" id="papan"></div></div></div>
      <section class="jd-bar" id="barPilih" aria-label="Ujian terpilih" hidden></section>`;
    el = { papan: $("#papan"), gulir: $("#gulir"), laci: $("#laci"), masalah: $("#panelMasalah"), tombolMasalah: $("#btnMasalah"), bar: $("#barPilih") };
    gambarSemua();
    const wadah = $(".jd-papan", root);
    geser = J.Geser(wadah, {
      gulir: () => el.gulir, lekat: 130,
      ambil(x, e) { if (!bisaPindah(x.dataset.k)) return null; const r = x.getBoundingClientRect(); return { html: x.outerHTML.replace("di-laci", ""), lebar: Math.min(r.width, 220), pegang: Math.min(e.clientX - r.left, 200) }; },
      mulai(g) { g.u = unit.get(g.k); g.el.classList.add("diangkat"); wadah.classList.add("menggeser"); warnai(g.k); },
      gerak(g, x, y) {
        const e = document.elementFromPoint(x, y), s = e && e.closest(".uj-sel[data-t]");
        g.laci = !!(e && e.closest("#laci")); el.laci.classList.toggle("terima", g.laci && sim.uji.has(g.k));
        if (s === g.s) return;
        if (g.s) g.s.classList.remove("sasar"); g.s = s; g.hantu.classList.remove("boleh", "imbau", "hati", "larang"); g.pesan.textContent = "";
        if (!s) return;
        s.classList.add("sasar");
        const v = nilaiSel(g.u, s.dataset.t, Number(s.dataset.i)); g.hantu.classList.add(J.NILAI[v.n]);
        g.pesan.textContent = `${J.hariTgl(s.dataset.t)}, ${jam(aturan.sesi[Number(s.dataset.i) - 1])}${v.alasan ? `. ${v.alasan}` : ""}`;
      },
      lepas(g) { if (g.laci) { if (sim.uji.has(g.k)) terapkan([[g.k, null]]); } else if (g.s) letakkan(g.u, g.s.dataset.t, Number(g.s.dataset.i)); },
      selesai(g) { wadah.classList.remove("menggeser"); el.laci.classList.remove("terima"); g.el.classList.remove("diangkat"); bersihkan(); if (bisaPindah(T.pilih)) warnai(T.pilih); },
    });
    wadah.addEventListener("click", (e) => {
      if (J.baruGeser || e.target.closest("summary")) return;
      const x = e.target.closest("[data-k]"), s = e.target.closest(".uj-sel[data-t]");
      if (x) { T.pilih = T.pilih === x.dataset.k ? null : x.dataset.k; J.tipTutup(); gambarSemua(); return; }
      if (s && bisaPindah(T.pilih)) { letakkan(unit.get(T.pilih), s.dataset.t, Number(s.dataset.i)); return; }
      if (T.pilih && !e.target.closest("#laci")) { T.pilih = null; gambarSemua(); }
    });
    wadah.addEventListener("keydown", (e) => { const x = e.target.closest("[data-k]"); if (x && (e.key === "Enter" || e.key === " ")) { e.preventDefault(); T.pilih = x.dataset.k; gambarSemua(); const s = $("select", el.bar); if (s) s.focus(); } });
    wadah.addEventListener("change", (e) => { if (e.target.id === "laciKohor") { T.kohor = e.target.value; gambarLaci(); } });
    J.hidupkanLaci(el.laci, () => ({ sim, letak: sim.uji, semua: [...unit.keys()], nama: (k) => unit.get(k).judul, pasang: terapkan }));
    $(".jd-sim", root).addEventListener("click", (e) => {
      if (e.target.closest("#btnUrung")) balikkan(T.urung, T.ulang, 0); else if (e.target.closest("#btnUlang")) balikkan(T.ulang, T.urung, 1);
      else if (e.target.closest("#btnMasalah")) { T.masalah = !T.masalah; gambarMasalah(); }
    });
    if (bisaUbah()) $("#btnSesi").addEventListener("click", aturSesi);
    $("#sorot").addEventListener("input", (e) => { T.sorot = e.target.value.trim().toLowerCase(); gambarPapan(); gambarLaci(); });
    el.masalah.addEventListener("click", async (e) => { if (await J.aksiMasalah(e, sim, (id) => { T.pilih = id; gambarSemua(); const b = $(`.blok[data-k="${id}"]`, el.papan); if (b) { b.scrollIntoView({ block: "center", behavior: "smooth" }); b.classList.add("kedip"); } })) { J.segarkanLangkah(); gambarSemua(); } });
    el.bar.addEventListener("click", async (e) => {
      const a = e.target.closest("[data-aksi]"); if (!a) return;
      const id = T.pilih, p = sim.uji.get(id), u = unit.get(id);
      if (a.dataset.aksi === "tutup") { T.pilih = null; gambarSemua(); } else if (a.dataset.aksi === "lepas") terapkan([[id, null]]);
      else if (a.dataset.aksi === "kunci") terapkan([[id, { ...p, k: !p.k }]]);
      else if (a.dataset.aksi === "usul") { const r = usulRuang(u, p.t, p.i); if (r.length) terapkan([[id, { ...p, r }]]); else J.toast("Tidak ada ruang kosong yang cukup di sesi ini.", "bad"); }
      else if (a.dataset.aksi === "mk") J.halaman.editorMk(id);
      else if (a.dataset.aksi === "tanpa" && await J.tanya(`${esc(u.judul)} tidak diujikan?`, "Mata kuliah ini keluar dari papan UTS dan UAS semester ini. Bisa dikembalikan lewat Atur mata kuliah.", "Tidak diujikan")) {
        await J.Antre.tuntas(); if (await J.panggil("jd_simpan_mk", { p_id: id, p: { ...J.mkPenuh(id), ujian: false } }, `${u.judul} tidak diujikan.`)) await J.muat();
      }
    });
    el.bar.addEventListener("change", (e) => {
      const id = T.pilih, p = sim.uji.get(id), u = unit.get(id); if (!p) return;
      if (e.target.dataset.ruang) { const k = e.target.dataset.ruang; terapkan([[id, { ...p, r: e.target.checked ? [...p.r, k] : p.r.filter((r) => r !== k) }]]); return; }
      if (!e.target.dataset.atur) return;
      const q = { ...p, [e.target.dataset.atur]: e.target.dataset.atur === "i" ? Number(e.target.value) : e.target.value }, isi = terpakai(q.t, q.i, id);
      if (!q.r.length || q.r.some((r) => isi.has(r))) q.r = usulRuang(u, q.t, q.i);
      terapkan([[id, q]]);
    });
  };
  document.addEventListener("keydown", (e) => {
    if (!J.D || !sim || J.rute.tab !== "ujian" || J.rute.bagian !== "plot" || !$("#papan.uj") || $("#modalUtama").classList.contains("buka") || Swal.isVisible() || /^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName)) return;
    const c = e.ctrlKey || e.metaKey, t = e.key.toLowerCase();
    if (c && t === "z" && !e.shiftKey) { e.preventDefault(); balikkan(T.urung, T.ulang, 0); } else if (c && (t === "y" || (t === "z" && e.shiftKey))) { e.preventDefault(); balikkan(T.ulang, T.urung, 1); }
    else if (e.key === "Escape" && T.pilih) { T.pilih = null; gambarSemua(); }
    else if ((e.key === "Delete" || e.key === "Backspace") && bisaPindah(T.pilih) && sim.uji.has(T.pilih)) { e.preventDefault(); terapkan([[T.pilih, null]]); }
  });
  const bersihLama = J.halaman.bersih;
  J.halaman.bersih = () => { bersihLama(); if (geser) geser.batal(); };
})();
