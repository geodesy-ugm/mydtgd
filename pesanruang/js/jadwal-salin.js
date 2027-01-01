/* ============================================================
   Ambil dari semester lain — Simulasi Jadwal (MyDTGD 2.0)
   Jadwal Genap 2026/2027 dipakai lagi di Genap 2027/2028, atau dari semester yang kurikulumnya berbeda.
   Bagian atas: fungsi murni (diuji di Node, supabase/tests/uji_jadwal_salin.js). Bagian bawah: dialognya.
   MK dipasangkan berurutan menurut: MK yang sama di SIPORTO, setara antarkurikulum (siporto.mk_ekuivalen), nama yang sama.
   Hari, jam, dan ruang dipakai bila lama pertemuannya sama; selebihnya tetap di daftar "Belum dijadwalkan" beserta alasannya.
   ============================================================ */
(function (root, pabrik) {
  if (typeof module === "object" && module.exports) module.exports = pabrik(require("./jadwal-aturan.js"));
  else root.JadwalSalin = pabrik(root.JadwalAturan);
})(typeof self !== "undefined" ? self : this, function (A) {
  "use strict";
  const norma = (s) => String(s).toLowerCase().replace(/&/g, " dan ").replace(/penginderaan/g, "pengindraan").replace(/[^a-z0-9]+/g, " ").trim(), samaNama = (a, b) => norma(a.nama) === norma(b.nama);
  /** [[mk baru, mk lama], …] → Map mk → Set padanannya (dua arah). */
  function petaSetara(xs) { const m = new Map(), isi = (a, b) => { if (!m.has(a)) m.set(a, new Set()); m.get(a).add(b); }; (xs || []).forEach(([a, b]) => { isi(a, b); isi(b, a); }); return m; }
  const setaraDengan = (setara, a, b) => setara.has(a) && setara.get(a).has(b);

  /** Map id MK semester asal → { mk: MK semester ini, cara: "sama" | "setara" | "nama" }. Satu MK hanya dipasangkan sekali. */
  function pasangkanMk(asal, kini, setara) {
    const out = new Map(), pakai = new Set();
    [["sama", (a, b) => a.mk_id === b.mk_id], ["setara", (a, b) => setaraDengan(setara, a.mk_id, b.mk_id)], ["nama", samaNama]].forEach(([cara, cocok]) => asal.forEach((a) => {
      if (out.has(a.id)) return;
      const xs = kini.filter((b) => b.program === a.program && !pakai.has(b.id) && cocok(a, b)), mk = xs.find((b) => samaNama(a, b)) || xs[0];
      if (mk) { out.set(a.id, { mk, cara }); pakai.add(mk.id); }
    }));
    return out;
  }
  /** Map id kelas semester ini → kelas semester asal: label yang sama dulu, sisanya berurutan. */
  function pasangkanKelas(S, D, pasangan) {
    const pilah = (xs) => { const m = new Map(); xs.forEach((k) => { const g = `${k.mk}|${k.jenis}`; if (!m.has(g)) m.set(g, []); m.get(g).push(k); }); return m; }, asal = pilah(S.kelas), kini = pilah(D.kelas), out = new Map();
    pasangan.forEach(({ mk }, id) => ["teori", "praktikum"].forEach((jenis) => {
      const xs = (asal.get(`${id}|${jenis}`) || []).slice(), ys = kini.get(`${mk.id}|${jenis}`) || [];
      ys.forEach((y) => { const i = xs.findIndex((x) => x.label === y.label); if (i >= 0) out.set(y.id, xs.splice(i, 1)[0]); });
      ys.forEach((y) => { if (!out.has(y.id) && xs.length) out.set(y.id, xs.shift()); });
    }));
    return out;
  }
  /** Ruang departemen menurut kodenya (bila masih aktif), ruang SGLC dan luar departemen menurut gedung dan namanya. */
  function petaRuang(S, D) {
    const dep = new Set(D.ruang.filter((r) => r.aktif !== false).map((r) => r.kode)), nama = (r) => norma(`${r.gedung} ${r.nama}`), luar = new Map(D.ruang_luar.map((r) => [nama(r), r.id])), asal = new Map(S.ruang_luar.map((r) => [r.id, r]));
    return (r) => { if (!r) return null; if (r[0] === "D") return dep.has(r.slice(2)) ? r : null; const x = asal.get(r.slice(2)), id = x && luar.get(nama(x)); return id ? `L:${id}` : null; };
  }
  const TIDAK_ADA = "tidak ada di semester asal", BELUM = "di semester asal belum dijadwalkan";

  /** S, D = jd_data semester asal dan semester ini; pos = Map "kelas:ke" → { h, s, r, a } semester asal.
      Hasil: { letak: Map, jumlah, belum: [{ judul, sebab, n }], tanpaRuang: [judul], lepas: [nama MK asal yang tidak dipakai], cara: { sama, setara, nama } } */
  function salinKuliah(S, D, setara, pos) {
    const pasangan = pasangkanMk(S.mk, D.mk, setara), kelas = pasangkanKelas(S, D, pasangan), ruang = petaRuang(S, D), ada = new Set([...pasangan.values()].map((x) => x.mk.id)), letak = new Map(), belum = [], tanpaRuang = []; let jumlah = 0;
    D.kelas.forEach((k) => {
      const x = kelas.get(k.id), sisa = x ? x.pola.map((l, i) => [l, i]) : [], sebab = new Map(), gagal = (s) => sebab.set(s, (sebab.get(s) || 0) + 1);
      k.pola.forEach((lama, i) => {
        jumlah++;
        if (!x) { gagal(ada.has(k.mk) ? "kelas baru" : TIDAK_ADA); return; }
        const j = sisa.findIndex(([l]) => l === lama); if (j < 0) { gagal("lama pertemuannya berubah"); return; }
        const p = pos.get(`${x.id}:${sisa.splice(j, 1)[0][1] + 1}`); if (!p) { gagal(BELUM); return; }
        const r = ruang(p.r); if (p.r && !r) tanpaRuang.push(k.judul);
        letak.set(`${k.id}:${i + 1}`, { h: p.h, s: p.s, r, a: p.a && ruang(`D:${p.a}`) ? p.a : null, k: false });
      });
      sebab.forEach((n, s) => belum.push({ judul: k.judul, sebab: s, n }));
    });
    return { letak, jumlah, belum, tanpaRuang, lepas: S.mk.filter((m) => !pasangan.has(m.id)).map((m) => m.nama), cara: hitungCara(pasangan) };
  }
  const hitungCara = (pasangan) => { const o = { sama: 0, setara: 0, nama: 0 }; pasangan.forEach((x) => { o[x.cara]++; }); return o; };

  const hariUjian = (at) => { const xs = []; for (let t = Date.parse(`${at.mulai}T00:00:00Z`); t <= Date.parse(`${at.selesai}T00:00:00Z`); t += 864e5) { const d = new Date(t).toISOString().slice(0, 10); if (A.tanggalBoleh(at, d)) xs.push(d); } return xs; };
  /** Ujian: hari ujian ke-n semester asal menjadi hari ujian ke-n semester ini (hari libur kedua semester diperhitungkan), sesinya tetap. uji = Map MK asal → { t, i, r }. */
  function salinUjian(S, D, setara, uji, atAsal, atKini) {
    const unit = A.unitUjian(A.siapkan(D)), pasangan = pasangkanMk(S.mk, D.mk.filter((m) => unit.has(m.id)), setara), asal = new Map([...pasangan].map(([a, x]) => [x.mk.id, a])), ruang = petaRuang(S, D), dari = hariUjian(atAsal), ke = hariUjian(atKini), letak = new Map(), belum = [], tanpaRuang = [];
    unit.forEach((u, id) => {
      const a = asal.get(id), p = a && uji.get(a), gagal = (sebab) => belum.push({ judul: u.judul, sebab, n: 1 });
      if (!a) { gagal(TIDAK_ADA); return; } if (!p) { gagal(BELUM); return; }
      const t = ke[dari.indexOf(p.t)]; if (!t) { gagal("hari ujiannya tidak ada padanannya"); return; }
      const r = p.r.map(ruang).filter(Boolean); if (p.r.length && !r.length) tanpaRuang.push(u.judul);
      letak.set(id, { t, i: p.i, r, k: false });
    });
    return { letak, jumlah: unit.size, belum, tanpaRuang, lepas: [], cara: hitungCara(pasangan) };
  }

  /** MK semester asal yang belum ada di semester ini, siap dikirim ke jd_impor beserta kelas, kuota, pertemuan, dan dosennya. katalog = jd_katalog(...).mk */
  function rencanaTambah(S, D, setara, katalog) {
    const pasangan = pasangkanMk(S.mk, D.mk, setara), ada = new Set(D.mk.map((m) => `${m.program}|${m.mk_id}`)), dosen = new Set(D.dosen.map((d) => d.id)), rows = [], tanpa = [], jumlah = (xs) => xs.reduce((n, x) => n + x, 0);
    S.mk.forEach((a) => {
      if (pasangan.has(a.id)) return;
      const jenjang = A.jenjangProgram(a.program), cari = (f) => katalog.filter((q) => q.jenjang === jenjang && !ada.has(`${a.program}|${q.id}`) && f(q)).sort((x, y) => y.tahun - x.tahun || samaNama(y, a) - samaNama(x, a))[0];
      const q = cari((x) => x.id === a.mk_id) || cari((x) => setaraDengan(setara, a.mk_id, x.id)) || cari((x) => samaNama(x, a));
      if (!q || !q.sks) { tanpa.push({ nama: a.nama, sebab: q ? "SKS-nya belum diisi di SIPORTO" : "tidak aktif lagi di SIPORTO dan tidak ada padanannya" }); return; }
      ada.add(`${a.program}|${q.id}`);
      const sama = q.id === a.mk_id, tetap = sama && a.sks_teori + a.sks_praktikum === q.sks, sks = { teori: tetap ? a.sks_teori : q.sks - q.praktikum, praktikum: tetap ? a.sks_praktikum : q.praktikum }, ks = S.kelas.filter((k) => k.mk === a.id);
      const kelas = ["teori", "praktikum"].flatMap((jenis) => {
        if (!sks[jenis]) return [];
        const xs = ks.filter((k) => k.jenis === jenis), perlu = sks[jenis] * (jenis === "teori" ? 1 : 3);
        return (xs.length ? xs : ks).map((k) => ({ jenis, label: k.label, kuota: k.kuota, dosen: k.dosen.filter((d) => dosen.has(d)), luar: k.luar || "", ...(k.peserta && k.peserta.length ? { peserta: k.peserta } : {}), ...(xs.length && (tetap || jumlah(k.pola) === perlu) ? { pola: k.pola } : {}) }));
      });
      rows.push({ program: a.program, mk_id: q.id, ke: (sama ? a.ke : q.ke || a.ke) || "", sifat: sama ? a.sifat : q.sifat || a.sifat, teori: sks.teori, praktikum: sks.praktikum, ujian: a.ujian !== false, kelas, nama: q.nama });
    });
    return { rows, tanpa };
  }
  const POLA_TEORI = [[], [1], [2], [2, 1], [2, 2], [3, 2], [3, 3]];
  /** Semester ini seandainya rows sudah diimpor; hanya untuk menghitung ringkasan sebelum dikirim. */
  function andaikan(D, rows) {
    const mk = rows.map((r) => ({ id: `+${r.program}|${r.mk_id}`, mk_id: r.mk_id, program: r.program, nama: r.nama, ke: r.ke || null, sifat: r.sifat, sks_teori: r.teori, sks_praktikum: r.praktikum, ujian: r.ujian }));
    const kelas = rows.flatMap((r, i) => r.kelas.map((k) => ({ ...k, id: `${mk[i].id}|${k.jenis}|${k.label}`, mk: mk[i].id, peserta: k.peserta || null, judul: `${r.program === "S1" ? `${r.ke}${k.label} ` : ""}${r.nama}${r.program === "S1" ? "" : ` ${A.teksProgram([r.program]) || r.program}`}`, pola: k.pola || (k.jenis === "teori" ? POLA_TEORI[r.teori] || [r.teori] : Array(r.praktikum).fill(3)) })));
    return { ...D, mk: [...D.mk, ...mk], kelas: [...D.kelas, ...kelas] };
  }
  return { petaSetara, pasangkanMk, pasangkanKelas, salinKuliah, salinUjian, rencanaTambah, andaikan, hariUjian };
});

/* ================================================================== dialog */
if (typeof window !== "undefined" && window.Jadwal) (function () {
  "use strict";
  const J = window.Jadwal, A = window.JadwalAturan, S = window.JadwalSalin, U = window.PR, { esc } = U, { $ } = J;
  const NAMA = { kuliah: "jadwal kuliah", uts: "jadwal UTS", uas: "jadwal UAS" };
  /** Semester lain yang sama-sama gasal atau genap: yang sudah lewat dulu, mulai dari yang terbaru. */
  J.semesterLain = () => { const k = J.D.semester.kode; return J.D.daftar.filter((s) => s.kode !== k && s.kode.slice(-1) === k.slice(-1)).sort((a, b) => (b.kode < k) - (a.kode < k) || (a.kode < b.kode ? 1 : -1)); };
  const sebutkan = (xs, n = 6) => esc(xs.length > n ? `${xs.slice(0, n).join(", ")}, dan ${xs.length - n} lainnya` : A.daftar(xs));
  /** Daftar yang perlu diatur manual, dikelompokkan menurut alasannya. */
  function htmlManual(h) {
    const per = new Map(); h.belum.forEach((x) => { if (!per.has(x.sebab)) per.set(x.sebab, []); per.get(x.sebab).push(x); });
    const baris = [...per].map(([sebab, xs]) => `<li class="lunak"><b>${xs.reduce((n, x) => n + x.n, 0)}</b> ${esc(sebab)}: ${sebutkan(xs.map((x) => x.judul))}</li>`);
    if (h.tanpaRuang.length) baris.push(`<li class="lunak"><b>${h.tanpaRuang.length}</b> ruangnya tidak ada lagi, perlu dipilih: ${sebutkan(h.tanpaRuang)}</li>`);
    return baris.length ? `<h4 class="jd-sub-judul">Perlu diatur sendiri</h4><ul class="jd-sisa">${baris.join("")}</ul>` : "";
  }

  J.halaman.ambil = (jenis) => {
    const kini = J.D.semester, daftar = J.semesterLain(), genap = kini.kode.endsWith("-2") ? "genap" : "gasal", kuliah = jenis === "kuliah";
    if (!daftar.length) {
      J.modal("Ambil dari semester lain", `<p>Belum ada semester ${genap} lain di Simulasi Jadwal.</p><p class="muted">Jadwal ${esc(kini.label)} yang disusun sekarang nanti bisa diambil dari sini, saat menyiapkan semester ${genap} tahun berikutnya.</p><div class="jd-kaki-form"><button type="button" class="btn-mini" data-tutup>Tutup</button></div>`, { sempit: true });
      return;
    }
    const w = J.modal("Ambil dari semester lain", `<p class="jd-sub">Hari, jam, dan ruang dipakai lagi untuk mata kuliah yang sama. Kelas dan dosen yang sudah diatur di ${esc(kini.label)} tidak berubah.</p>
      <div class="jd-baris-form"><div class="form-group"><label for="ambSem">Semester asal</label><select id="ambSem">${daftar.map((s) => `<option value="${s.kode}">${esc(s.label)}</option>`).join("")}</select></div><div class="form-group"><label for="ambSim">Simulasi</label><select id="ambSim" disabled></select></div></div>
      <div id="ambIsi"></div><div class="jd-kaki-form"><button type="button" class="btn-mini" data-tutup>Batal</button><button type="button" class="btn-mini primer besar" id="ambKirim" disabled></button></div>`, { sempit: true });
    const st = { asal: null, sim: null, tambah: true, rencana: { rows: [], tanpa: [] }, bahan: null }, isi = $("#ambIsi", w), kirim = $("#ambKirim", w), pilihSim = $("#ambSim", w), sekarang = J.sim(jenis);
    const kosong = sekarang && !sekarang.final && !(kuliah ? sekarang.pos : sekarang.uji).size ? sekarang : null;      // simulasi yang sedang dibuka masih kosong: isi yang itu
    const posisi = (s) => new Map(kuliah ? s.posisi.map(([k, ke, h, slot, r, a]) => [`${k}:${ke}`, { h, s: slot, r, a }]) : s.ujian.map(([m, t, i, r]) => [m, { t, i, r }]));
    const aturanAsal = (s) => { const c = st.asal.semester; return { ...s.pengaturan, mulai: c[`${jenis}_mulai`], selesai: c[`${jenis}_selesai`], libur: new Set(c.libur.map((l) => l.t)) }; };
    const salin = (D) => { const s = st.sim; return kuliah ? S.salinKuliah(st.asal, D, st.setara, posisi(s)) : S.salinUjian(st.asal, D, st.setara, posisi(s), aturanAsal(s), { ...J.aturanUjian({ jenis, pengaturan: s.pengaturan }) }); };

    function gambar() {
      const label = esc(st.asal.semester.label), satuan = kuliah ? "pertemuan" : "ujian"; kirim.disabled = true; kirim.textContent = kosong ? `Pasang ke ${kosong.nama}` : "Buat simulasi baru";
      if (!st.sim) { isi.innerHTML = `<p class="jd-hitung warn">${label} belum punya ${NAMA[jenis]} yang terisi.</p>`; return; }
      const { rows, tanpa } = st.rencana, pakai = st.tambah && rows.length, h = salin(pakai ? S.andaikan(J.D, rows) : J.D), c = h.cara; st.hasil = h;
      isi.innerHTML = `<p class="jd-hitung${h.letak.size ? "" : " warn"}"><b>${h.letak.size} dari ${h.jumlah} ${satuan}</b> bisa memakai ${kuliah ? "hari dan jam" : "hari ujian dan sesi"} ${label}.${c.setara + c.nama ? ` ${c.setara + c.nama} mata kuliah dicocokkan lewat kesetaraan kurikulum atau namanya.` : ""}</p>
        ${kuliah && rows.length ? `<label class="cek jd-ambil-mk"><input type="checkbox" id="ambTambah" ${st.tambah ? "checked" : ""}><span>Tambahkan ${rows.length} mata kuliah yang belum ada di ${esc(kini.label)}<small>${sebutkan(rows.map((r) => r.nama), 4)}. Kelas, kuota, dan dosennya ikut ${label}.</small></span></label>` : ""}
        ${htmlManual(h)}
        ${kuliah && (pakai ? tanpa.length : h.lepas.length) ? `<p class="muted kecil">Tidak dipakai: ${pakai ? sebutkan(tanpa.map((x) => `${x.nama} (${x.sebab})`), 4) : sebutkan(h.lepas)}.</p>` : ""}`;
      kirim.disabled = !h.letak.size;
    }
    async function muatAsal() {
      const kode = $("#ambSem", w).value; kirim.disabled = true; pilihSim.disabled = true; pilihSim.innerHTML = ""; isi.innerHTML = '<div class="jd-muat"><div class="loader"></div><p>Membaca jadwalnya…</p></div>';
      try {
        if (!st.bahan) { const [pasang, kat] = await Promise.all([U.rpc("jd_setara"), kuliah ? U.rpc("jd_katalog", { p_semester: kini.kode }) : { mk: [] }]); st.bahan = kat.mk; st.setara = S.petaSetara(pasang); }
        const asal = await U.rpc("jd_data", { p_semester: kode }); if (!document.contains(w) || $("#ambSem", w).value !== kode) return;
        st.asal = asal;
      } catch (e) { isi.innerHTML = `<p class="jd-hitung warn">${esc(J.galat(e))}</p>`; return; }
      const xs = st.asal.simulasi.filter((s) => s.jenis === jenis && (kuliah ? s.posisi : s.ujian).length); st.sim = xs.find((s) => s.final) || xs[xs.length - 1] || null;
      pilihSim.innerHTML = xs.map((s) => `<option value="${s.id}"${s === st.sim ? " selected" : ""}>${esc(s.nama)}${s.final ? " (final)" : ""}</option>`).join(""); pilihSim.disabled = xs.length < 2;
      st.rencana = kuliah ? S.rencanaTambah(st.asal, J.D, st.setara, st.bahan) : { rows: [], tanpa: [] }; gambar();
    }
    async function jalankan() {
      const { rows } = st.rencana, label = st.asal.semester.label; J.tutupModal(); await J.Antre.tuntas();
      if (kuliah && st.tambah && rows.length) { if (!await J.panggil("jd_impor", { p_semester: kini.kode, p_rows: rows.map(({ nama, ...r }) => r) })) return; await J.muat(); }
      let id = kosong && kosong.id;
      if (!id) {
        const ada = new Set(J.D.simulasi.filter((s) => s.jenis === jenis).map((s) => s.nama.toLowerCase())); let nama = `Dari ${label}`, n = 1; while (ada.has(nama.toLowerCase())) nama = `Dari ${label} (${++n})`;
        id = await J.panggil("jd_buat_simulasi", { p_semester: kini.kode, p_jenis: jenis, p_nama: nama, p_salin: null }); if (!id) return;
      }
      if (!kuliah && !await J.panggil("jd_ubah_simulasi", { p_id: id, p: { pengaturan: { sesi: st.sim.pengaturan.sesi, maks: st.sim.pengaturan.maks, isi: st.sim.pengaturan.isi, sabtu: st.sim.pengaturan.sabtu } } })) { await J.muat(); return; }
      J.pilihan[jenis] = id; J.simpanLokal(`sim.${kini.kode}.${jenis}`, id); await J.muat();
      const sim = J.sim(jenis), h = salin(J.D), tempat = kuliah ? sim.pos : sim.uji; h.letak.forEach((p, k) => tempat.set(k, p));
      J.hitungUlang(sim); J.Antre.catat(sim, [...h.letak.keys()]); await J.Antre.tuntas(); J.ke(kuliah ? { tab: "kuliah", langkah: "plot" } : { tab: "ujian", ujian: jenis, bagian: "plot" });
      const sisa = h.jumlah - h.letak.size, { keras, lunak, imbauan } = sim.hasil, catatan = [[keras.length, "bentrok"], [lunak.length, "perlu perhatian"], [imbauan.length, "imbauan"]].filter((x) => x[0]).map((x) => x.join(" "));
      const m = J.modal(`Jadwal ${label} sudah diambil`, `<p class="jd-hitung${keras.length ? " warn" : ""}"><b>${h.letak.size} dari ${h.jumlah} ${kuliah ? "pertemuan" : "ujian"}</b> terpasang di ${esc(sim.nama)}${catatan.length ? `: ${A.daftar(catatan)}` : ", tanpa bentrok"}.</p>${htmlManual(h)}
        <div class="jd-kaki-form"><button type="button" class="btn-mini${sisa ? "" : " primer besar"}" data-tutup>Lihat papan</button>${sisa ? `<button type="button" class="btn-mini primer besar" id="ambSusun">Susun otomatis ${sisa} yang belum</button>` : ""}</div>`, { sempit: true });
      if (sisa) $("#ambSusun", m).addEventListener("click", () => { J.tutupModal(); $("#laci [data-aksi=susun]").click(); });
    }
    w.addEventListener("change", (e) => { if (e.target.id === "ambSem") muatAsal(); else if (e.target.id === "ambSim") { st.sim = st.asal.simulasi.find((s) => s.id === e.target.value); gambar(); } else if (e.target.id === "ambTambah") { st.tambah = e.target.checked; gambar(); } });
    kirim.addEventListener("click", () => { kirim.disabled = true; jalankan().catch((e) => J.toast(J.galat(e), "bad")); });
    muatAsal();
  };
})();
