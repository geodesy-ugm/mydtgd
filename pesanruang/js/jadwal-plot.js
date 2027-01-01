/* ==========================================================================
   Simulasi Jadwal — langkah 2: papan jadwal kuliah (seret & letakkan)
   --------------------------------------------------------------------------
   Baris papan = ruang / angkatan / dosen, kolom = 12 slot. Satu kotak = satu pertemuan mingguan satu kelas.
   Saat kotak diangkat (atau diklik), sel berwarna hijau = boleh, biru = ada imbauan, kuning = perlu perhatian, arsir merah = bentrok.
   Warna itu mengikuti tingkat tiap aturan (Aturan jadwal, jadwal-atur.js).
   Semua pemeriksaan memakai JadwalAturan; perubahan disimpan otomatis lewat J.Antre.
   ========================================================================== */
(function () {
  "use strict";
  const J = window.Jadwal, A = window.JadwalAturan, U = window.PR;
  const { esc } = U, { $, $$ } = J;

  /* ------------------------------------------------------------------ pembantu geser (dipakai papan kuliah & ujian)
     opsi: ambil(el, e) → { html, lebar } | null; mulai(g); gerak(g, x, y); lepas(g); selesai(g). Sentuh: tahan ± 0,3 detik. */
  J.Geser = (wadah, opsi) => {
    let g = null, tunda = 0;
    const gulir = () => {
      if (!g || !g.aktif) return;
      const el = opsi.gulir && opsi.gulir(), B = 56, L = 14;
      if (el) {
        const r = el.getBoundingClientRect();
        if (g.x > r.left && g.x < r.right && g.y > r.top && g.y < r.bottom) el.scrollBy(g.x < r.left + B + (opsi.lekat || 0) ? -L : g.x > r.right - B ? L : 0, g.y < r.top + B + 40 ? -L : g.y > r.bottom - B ? L : 0);
      }
      if (g.y < 40) scrollBy(0, -L); else if (g.y > innerHeight - 40) scrollBy(0, L);
      g.raf = requestAnimationFrame(gulir);
    };
    const angkat = () => {
      g.aktif = true; J.tipTutup();
      const h = document.createElement("div");
      h.className = "jd-hantu"; h.innerHTML = `${g.o.html}<p></p>`; h.style.width = `${g.o.lebar}px`;
      document.body.append(h); g.hantu = h; g.pesan = $("p", h);
      document.body.classList.add("jd-geser");
      opsi.mulai(g); pindah(); g.raf = requestAnimationFrame(gulir);
    };
    const pindah = () => { g.hantu.style.transform = `translate(${g.x - Math.min(g.o.pegang, g.o.lebar - 12)}px, ${g.y - 18}px)`; opsi.gerak(g, g.x, g.y); };
    const selesai = (lepas) => {
      clearTimeout(tunda); if (!g) return;
      const x = g; g = null; cancelAnimationFrame(x.raf);
      document.removeEventListener("pointermove", saatGerak); document.removeEventListener("pointerup", saatLepas); document.removeEventListener("pointercancel", saatBatal); document.removeEventListener("keydown", saatTombol, true);
      if (!x.aktif) return;
      x.hantu.remove(); document.body.classList.remove("jd-geser"); x.el.removeEventListener("touchmove", cegah);
      J.baruGeser = true; setTimeout(() => { J.baruGeser = false; }, 30);           // klik setelah geser tidak memilih kotak
      if (lepas) opsi.lepas(x);
      opsi.selesai(x);
    };
    const cegah = (e) => { if (g && g.aktif) e.preventDefault(); };                 // layar tidak ikut bergulir saat menggeser dengan jari
    const saatGerak = (e) => {
      if (!g || e.pointerId !== g.id) return;
      g.x = e.clientX; g.y = e.clientY;
      if (g.aktif) { pindah(); return; }
      const jauh = Math.hypot(g.x - g.x0, g.y - g.y0);
      if (g.sentuh) { if (jauh > 10) selesai(false); } else if (jauh > 5) angkat();
    };
    const saatLepas = (e) => { if (g && e.pointerId === g.id) selesai(true); };
    const saatBatal = () => selesai(false);
    const saatTombol = (e) => { if (e.key === "Escape" && g && g.aktif) { e.stopPropagation(); selesai(false); } };
    wadah.addEventListener("pointerdown", (e) => {
      if (e.button !== 0 || !J.ubah) return;
      const el = e.target.closest("[data-k]"); if (!el || g) return;
      const o = opsi.ambil(el, e); if (!o) return;
      g = { el, k: el.dataset.k, o, id: e.pointerId, x0: e.clientX, y0: e.clientY, x: e.clientX, y: e.clientY, sentuh: e.pointerType !== "mouse", aktif: false };
      document.addEventListener("pointermove", saatGerak); document.addEventListener("pointerup", saatLepas); document.addEventListener("pointercancel", saatBatal); document.addEventListener("keydown", saatTombol, true);
      if (g.sentuh) el.addEventListener("touchmove", cegah, { passive: false });
      if (g.sentuh) tunda = setTimeout(() => { if (g) { angkat(); if (navigator.vibrate) navigator.vibrate(15); } }, 320);
    });
    wadah.addEventListener("contextmenu", (e) => { if (g && g.sentuh) e.preventDefault(); });
    return { batal: () => selesai(false) };
  };

  /* ------------------------------------------------------------------ keadaan papan */
  const T = { tampilan: J.bacaLokal("tampilan", "ruang"), hari: J.bacaLokal("hari", 1), sidang: J.bacaLokal("sidang", false), ket: J.bacaLokal("ket", true), sorot: "", kohor: "", masalah: false, pilih: null, urung: [], ulang: [], simId: null };
  const kol = (s) => s + 1 + (s > A.JEDA_SIANG ? 1 : 0);                       // kolom CSS: 1 nama, 2–7 slot 1–6, 8 jeda, 9–14 slot 7–12
  const jam = (t) => t.replace(":", ".");
  let sim = null, K = null, baris = new Map(), geser = null, el = {};

  const hariAda = () => { const xs = [1, 2, 3, 4, 5]; if (J.D.semester.sabtu || [...sim.pos.values()].some((p) => p.h === 6)) xs.push(6); return xs; };
  const bisaUbah = () => J.ubah && !sim.final;
  const bisaPindah = (k) => !!k && bisaUbah() && K.blok.has(k) && !(sim.pos.get(k) || {}).k;
  const namaKet = (b) => (b.bagian > 1 ? ` (${b.ke}/${b.bagian})` : "");
  const tersorot = (b) => !T.sorot || `${b.judul} ${b.m.kode} ${J.kodeDosen(b.dosen)} ${b.dosen.map((d) => (J.K.dosen.get(d) || {}).nama).join(" ")}`.toLowerCase().includes(T.sorot);

  /* ------------------------------------------------------------------ baris menurut tampilan */
  function susunBaris() {
    const out = [];
    if (T.tampilan === "ruang") {
      const terpakai = new Set([...sim.pos.values()].flatMap((p) => [p.r, p.a && `D:${p.a}`]).filter(Boolean));
      const grup = [["kuliah", "Ruang kuliah"], ["lab", "Laboratorium"], ["sidang", "Ruang sidang dan rapat"], ["lainnya", "Lainnya"], ["luar", "SGLC dan luar departemen"]];
      grup.forEach(([g, nama]) => [...K.ruang.values()].filter((r) => r.kelompok === g && (r.aktif || terpakai.has(r.kunci)) && ((g !== "sidang" || T.sidang) && g !== "lainnya" || terpakai.has(r.kunci)))
        .forEach((r) => out.push({ grup: nama, kunci: r.kunci, ruang: r.kunci, nama: r.nama, ket: r.kapasitas ? `${r.kapasitas} kursi` : r.bebas ? "bersama" : "kapasitas?", utama: r.briefing ? "briefing praktikum" : r.prioritas ? A.teksProgram(r.prioritas, "") : "", r, cocok: (b, p) => p.r === r.kunci })));
      if ([...sim.pos].some(([k, p]) => !p.r && K.blok.has(k))) out.push({ grup: "Belum ada ruang", kunci: "-", ruang: null, nama: "Tanpa ruang", ket: "", cocok: (b, p) => !p.r });
    } else if (T.tampilan === "angkatan") {
      const g = new Map();
      K.blok.forEach((b) => { if (!g.has(b.kohor)) g.set(b.kohor, { m: b.m, label: new Set() }); if (b.kel) b.kel.forEach((l) => g.get(b.kohor).label.add(l)); });
      [...g].sort((a, b) => A.PROGRAM.indexOf(a[1].m.program) - A.PROGRAM.indexOf(b[1].m.program) || (a[1].m.ke || 99) - (b[1].m.ke || 99)).forEach(([kohor, { m, label }]) => {
        const nama = (l) => (m.program === "S1" ? `${m.ke || "S1"}${l || ""}` : `${m.program === "IUP" ? "IUP" : J.PROGRAM[m.program]}${m.ke ? ` ${m.ke}` : ""}${l && m.program !== "IUP" ? l : ""}`);
        (label.size > 1 ? [...label].sort() : [null]).forEach((l) => out.push({ grup: m.program === "S1" ? "Sarjana" : m.program === "IUP" ? "IUP" : "Pascasarjana", kunci: `${kohor}|${l || ""}`, kohor, nama: nama(l), ket: "", warna: J.kelasWarna(m), cocok: (b) => b.kohor === kohor && (!l || !b.kel || b.kel.includes(l)) }));
      });
    } else {
      const ada = new Set([...K.blok.values()].flatMap((b) => b.dosen));
      J.D.dosen.filter((d) => ada.has(d.id)).forEach((d) => out.push({ grup: "Dosen pengampu", kunci: d.id, nama: d.kode, ket: d.nama, cocok: (b) => b.dosen.includes(d.id) }));
    }
    baris = new Map(out.map((b) => [b.kunci, b]));
    return out;
  }

  /* ------------------------------------------------------------------ gambar papan */
  function htmlBlok(b, p, gaya = "", tambahan = "") {
    const t = sim.hasil.perBlok.get(b.key), kls = ["blok", J.kelasWarna(b.m), tambahan];
    if (b.jenis === "praktikum") kls.push("prak");
    if (p && b.lama === 1) kls.push("sempit");
    if (t && t.keras) kls.push("keras"); else if (t && t.lunak && p) kls.push("lunak"); else if (t && t.imbauan && p) kls.push("imbau");
    if (p && p.k) kls.push("terkunci");
    if (T.pilih === b.key) kls.push("pilih");
    if (!tersorot(b)) kls.push("redup");
    return `<div class="${kls.filter(Boolean).join(" ")}" data-k="${b.key}" role="button" tabindex="0" ${gaya}><b>${esc(b.judul)}</b><span>${esc(b.dosen.length ? J.kodeDosen(b.dosen) : K.kelas.get(b.kelas).luar || "tanpa dosen")}${esc(namaKet(b))}</span></div>`;
  }
  function htmlBarisHari(h, br) {
    const xs = [];
    sim.pos.forEach((p, k) => {
      const b = K.blok.get(k); if (!b || p.h !== h) return;
      if (br.cocok(b, p)) xs.push({ b, p, s: p.s, e: p.s + b.lama - 1 });
      if (T.tampilan === "ruang" && p.a && br.kunci === `D:${p.a}`) xs.push({ b, p, s: p.s, e: p.s, arah: true });
    });
    xs.sort((x, y) => x.s - y.s || (x.b.judul < y.b.judul ? -1 : 1));
    const ujung = []; xs.forEach((x) => { let i = ujung.findIndex((e) => e < x.s); if (i < 0) i = ujung.push(0) - 1; ujung[i] = x.e; x.lajur = i + 1; });
    const n = Math.max(1, ujung.length), r = br.r, ft = br.kohor && K.jamBracket.get(br.kohor);
    let sel = "";
    for (let s = 1; s <= 12; s++) {
      const tutup = K.tutup.has(h * 100 + s) || (r && r.jatah && !r.jatah.has(h * 10 + Math.ceil(s / 3))), jamFt = ft && ft.has(h * 10 + Math.ceil(s / 3));
      sel += `<i class="sel${tutup ? " tutup" : jamFt ? " ft" : K.kosong.has(h * 100 + s) ? " anjur" : ""}${s % 3 === 1 ? " awal" : ""}" data-s="${s}" style="grid-column:${kol(s)}"></i>`;
    }
    sel += '<i class="jeda"></i>';
    return `<div class="mx-baris" data-hari="${h}" data-baris="${esc(br.kunci)}" style="--lajur:${n}"><div class="mx-nama${br.warna ? ` ${br.warna}` : ""}${br.nama.length > 11 ? " panjang" : ""}" title="${esc(br.nama)}${br.ket ? `, ${esc(br.ket)}` : ""}${br.utama ? `. Diprioritaskan untuk ${esc(br.utama)}` : ""}"><b>${esc(br.nama)}</b><small>${esc(br.ket)}</small>${br.utama ? `<small class="utama">untuk ${esc(br.utama)}</small>` : ""}</div>${sel}${xs.map((x) => (x.arah
      ? `<div class="blok arah ${J.kelasWarna(x.b.m)}${T.pilih === x.b.key ? " pilih" : ""}${tersorot(x.b) ? "" : " redup"}" data-k="${x.b.key}" data-arah role="button" tabindex="0" style="grid-column:${kol(x.s)};grid-row:${x.lajur}"><b>Briefing</b><span>${esc(x.b.judul)}</span></div>`
      : htmlBlok(x.b, x.p, `style="grid-column:${kol(x.s)} / ${kol(x.e) + 1};grid-row:${x.lajur}"`))).join("")}</div>`;
  }
  /** Keterangan jam di bawah kepala papan: jam yang dianjurkan kosong, waktu salat Jumat, dan jam MK bersama FT semester ini. */
  function htmlPita(h) {
    const xs = [], rentang = (f) => { const s = K.slot.map((x) => x.no).filter(f); return s.length ? `${kol(s[0])} / ${kol(s[s.length - 1]) + 1}` : ""; };
    K.atur.kosong.filter((w) => w.hari === h && K.tk("jamkosong")).forEach((w) => { const c = rentang((s) => K.kosong.get(h * 100 + s) === w), t = `${jam(w.mulai)}–${jam(w.selesai)} dianjurkan kosong${w.ket ? ` untuk ${w.ket}` : ""}`; if (c) xs.push(`<span class="pita-anjur" style="grid-column:${c}" title="${esc(t)}"><b>Dianjurkan kosong</b> ${esc(w.ket)}</span>`); });
    if (h === 5 && K.tutup.has(506)) xs.push(`<span class="pita-tutup" style="grid-column:${kol(6)}">Salat Jumat</span>`);
    K.jamBracket.forEach((m, kohor) => { const [p, ke] = kohor.split("|"), smt = `${p === "IUP" ? "IUP " : ""}smt ${ke}`; [1, 2, 3, 4].forEach((n) => { const mk = m.get(h * 10 + n); if (mk) xs.push(`<span class="pita-ft" style="grid-column:${kol(n * 3 - 2)} / ${kol(n * 3) + 1}" title="${esc(`Jam MK bersama FT ${smt}: ${A.daftar(mk)}`)}"><b>Jam MK FT ${esc(smt)}</b> ${esc(A.daftar(mk))}</span>`); }); });
    return xs.length ? `<div class="mx-pita">${xs.join("")}</div>` : "";
  }
  function gambarPapan() {
    const brs = susunBaris(), hs = T.hari ? [T.hari] : hariAda(), kepala = { ruang: "Ruang", angkatan: "Kelas", dosen: "Dosen" }[T.tampilan];
    let html = `<div class="mx-kepala"><div class="mx-pojok">${kepala}</div>${[1, 2, 3, 4].map((s) => `<div class="mx-sesi" style="grid-column:${kol(s * 3 - 2)} / span 3">Sesi ${s}</div>`).join("")}${K.slot.map((s) => `<div class="mx-jam${s.no % 3 === 1 ? " awal" : ""}" style="grid-column:${kol(s.no)}">${jam(s.mulai)}<small>${jam(s.selesai)}</small></div>`).join("")}</div>`;
    hs.forEach((h) => {
      if (!T.hari) html += `<div class="mx-hari" id="hari-${h}"><span>${A.HARI[h]}</span></div>`;
      html += htmlPita(h);
      let g = null;
      brs.forEach((br) => {
        if (br.grup !== g) { g = br.grup; html += `<div class="mx-grup"><span>${esc(g)}</span>${g === "SGLC dan luar departemen" && J.ubah ? '<button type="button" class="tautan" data-aksi="ruang">Atur daftar ruang</button>' : ""}</div>`; }
        html += htmlBarisHari(h, br);
      });
    });
    el.papan.innerHTML = html;
    el.papan.dataset.tampilan = T.tampilan;
    if (bisaPindah(T.pilih)) warnaiSel(T.pilih);
  }
  function gambarHari() {
    const per = new Map(), merah = new Set();
    sim.pos.forEach((p, k) => { if (!K.blok.has(k)) return; per.set(p.h, (per.get(p.h) || 0) + 1); const t = sim.hasil.perBlok.get(k); if (t && t.keras) merah.add(p.h); });
    el.hari.innerHTML = [...hariAda(), 0].map((h) => `<button type="button" data-hari-tab="${h}" class="${T.hari === h ? "aktif" : ""}" aria-pressed="${T.hari === h}">${h ? A.HARI[h] : "Semua hari"}${h ? `<small class="${merah.has(h) ? "bad" : ""}">${per.get(h) || 0}</small>` : ""}</button>`).join("");
  }
  const urutBlok = (a, b) => A.PROGRAM.indexOf(a.m.program) - A.PROGRAM.indexOf(b.m.program) || (a.m.ke || 99) - (b.m.ke || 99) || (a.m.nama < b.m.nama ? -1 : a.m.nama > b.m.nama ? 1 : a.judul < b.judul ? -1 : a.judul > b.judul ? 1 : a.ke - b.ke);
  function gambarLaci() {
    const sisa = [...K.blok.values()].filter((b) => !sim.pos.has(b.key)).sort(urutBlok), kohor = [...new Map([...K.blok.values()].sort(urutBlok).map((b) => [b.kohor, b.m])).entries()];
    const xs = sisa.filter((b) => (!T.kohor || b.kohor === T.kohor) && tersorot(b));
    el.laci.innerHTML = `<h3>Belum dijadwalkan <span>${sisa.length}</span></h3>${bisaUbah() ? J.tombolSusun(sisa.length) : ""}
      ${sisa.length ? `<select id="laciKohor" aria-label="Saring angkatan"><option value="">Semua angkatan</option>${kohor.map(([k, m]) => { const n = sisa.filter((b) => b.kohor === k).length; return n ? `<option value="${esc(k)}"${k === T.kohor ? " selected" : ""}>${esc(A.namaAngkatan(m))} (${n})</option>` : ""; }).join("")}</select>` : ""}
      <div class="laci-isi">${xs.length ? xs.map((b) => `<div class="laci-item">${htmlBlok(b, null, "", "di-laci")}<small>${b.lama} slot</small></div>`).join("") : `<p class="muted">${sisa.length ? "Tidak ada yang cocok dengan saringan." : "Semua pertemuan sudah ada di papan."}</p>`}</div>
      ${bisaUbah() ? '<p class="laci-kaki">Seret kotak ke papan. Lepas di sini untuk mengembalikannya.</p>' : ""}`;
  }

  /* ------------------------------------------------------------------ daftar masalah */
  J.htmlMasalah = (s) => {
    const info = (m) => A.PETA_ATURAN.get((s.jenis === "kuliah" ? "" : "u_") + m.jenis);
    const baris1 = (m, jenis) => {
      const i = jenis === "izin" && s.izin.find((x) => x.kunci === m.kunci);
      return `<li class="${jenis}"><span class="lbl">${info(m).label}</span><p>${esc(m.teks)}${i ? `<small>Dibolehkan${i.oleh ? ` ${esc(i.oleh)}` : ""}: ${esc(i.alasan)}</small>` : ""}</p><div><button type="button" class="btn-mini" data-lihat="${m.a}">Lihat</button>${J.ubah && !s.final ? (jenis === "izin" ? `<button type="button" class="btn-mini" data-cabut="${esc(m.kunci)}">Batalkan izin</button>` : m.keras && info(m).izin ? `<button type="button" class="btn-mini" data-izin="${esc(m.kunci)}">Bolehkan</button>` : "") : ""}</div></li>`;
    };
    const { keras, lunak, imbauan, dibolehkan } = s.hasil, blok = (judul, xs, jenis, ket) => (xs.length ? `<h4>${judul} <span>${xs.length}</span></h4>${ket ? `<p class="muted kecil">${ket}</p>` : ""}<ul>${xs.map((m) => baris1(m, jenis)).join("")}</ul>` : "");
    return blok("Bentrok", keras, "keras", "Harus beres sebelum simulasi bisa difinalkan. Bentrok ruang, jam, dan jatah ruang harus dipindah; yang lain bisa dibolehkan dengan alasan, mis. dosen mengajar bergantian.")
      + blok("Perlu diperhatikan", lunak, "lunak", "Tidak menghalangi final. Urut dari aturan yang didahulukan.") + blok("Imbauan", imbauan, "imbau", "Sebaiknya dihindari bila masih ada pilihan lain.") + blok("Bentrok yang dibolehkan", dibolehkan, "izin") || '<p class="muted">Tidak ada bentrok maupun catatan.</p>';
  };
  /** Klik di daftar masalah: izin diberikan/dicabut lewat RPC; "Lihat" ditangani pemanggil. */
  J.aksiMasalah = async (e, s, lihat) => {
    const l = e.target.closest("[data-lihat]"), i = e.target.closest("[data-izin]"), c = e.target.closest("[data-cabut]");
    if (l) { lihat(l.dataset.lihat); return false; }
    if (i) {
      const m = s.hasil.keras.find((x) => x.kunci === i.dataset.izin);
      const r = await J.swal({ title: "Bolehkan bentrok ini?", text: m.teks, input: "text", inputLabel: "Alasan", inputPlaceholder: m.jenis === "dosen" ? "Mis. mengajar bergantian" : "", inputAttributes: { maxlength: 200 }, showCancelButton: true, confirmButtonText: "Bolehkan", inputValidator: (v) => (v.trim() ? undefined : "Tulis alasannya.") });
      if (!r.isConfirmed) return false;
      await J.Antre.tuntas();
      if (!await J.panggil("jd_bolehkan", { p_simulasi: s.id, p_kunci: m.kunci, p_alasan: r.value.trim() })) return false;
      s.izin.push({ kunci: m.kunci, alasan: r.value.trim(), oleh: J.D.saya.nama }); s.izinSet.add(m.kunci);
    } else if (c) {
      if (!await J.panggil("jd_bolehkan", { p_simulasi: s.id, p_kunci: c.dataset.cabut, p_alasan: null })) return false;
      s.izin = s.izin.filter((x) => x.kunci !== c.dataset.cabut); s.izinSet.delete(c.dataset.cabut);
    } else return false;
    J.hitungUlang(s);
    return true;
  };
  function gambarMasalah() {
    J.isiTombolMasalah(el.tombolMasalah, sim.hasil, T.masalah);
    el.masalah.hidden = !T.masalah;
    if (T.masalah) el.masalah.innerHTML = J.htmlMasalah(sim);
  }
  function lihatBlok(k) {
    const p = sim.pos.get(k); if (!p) return;
    if (T.hari && T.hari !== p.h) { T.hari = p.h; J.simpanLokal("hari", p.h); }
    T.pilih = k; gambarSemua();
    const b = $(`.blok[data-k="${k}"]:not([data-arah])`, el.papan);
    if (b) { b.scrollIntoView({ block: "center", inline: "center", behavior: "smooth" }); b.classList.add("kedip"); }
  }

  /* ------------------------------------------------------------------ bar kotak terpilih */
  const opsiGrup = (xs, kini) => { const g = (ok) => xs.filter((x) => x.ok === ok).map((x) => `<option value="${esc(x.v)}"${x.v === kini ? " selected" : ""}>${esc(x.t)}</option>`).join(""); const a = g(true), b = g(false); return `${a ? `<optgroup label="Bisa">${a}</optgroup>` : ""}${b ? `<optgroup label="Bentrok">${b}</optgroup>` : ""}`; };
  function gambarBar() {
    const b = T.pilih && K.blok.get(T.pilih);
    if (!b) { el.bar.hidden = true; T.pilih = null; document.body.classList.remove("jd-ada-bar"); return; }
    const p = sim.pos.get(b.key), ubah = bisaUbah(), k = K.kelas.get(b.kelas), izin = sim.izinSet, coba = (q) => !A.cekTaruh(K, sim.pos, b.key, q, { izin }).keras.length;
    const ms = J.masalahKotak(sim.hasil, b.key);
    let atur = "";
    if (ubah && p) {
      const mati = p.k ? "disabled" : "", hs = (J.D.semester.sabtu || p.h === 6 ? [1, 2, 3, 4, 5, 6] : [1, 2, 3, 4, 5]).map((h) => ({ v: String(h), t: A.HARI[h], ok: coba({ ...p, h }) }));
      const js = []; for (let s = 1; s <= 13 - b.lama; s++) if (!(s <= 6 && s + b.lama - 1 > 6)) js.push({ v: String(s), t: A.jamBlok(K, b, { ...p, s }), ok: coba({ ...p, s }) });
      const rs = [...K.ruang.values()].filter((r) => (r.aktif && r.kelompok !== "lainnya") || r.kunci === p.r).map((r) => ({ v: r.kunci, t: `${r.nama}${r.kapasitas ? ` (${r.kapasitas})` : ""}${r.briefing ? ", briefing praktikum" : r.prioritas ? `, prioritas ${A.teksProgram(r.prioritas)}` : ""}`, ok: coba({ ...p, r: r.kunci }) }));
      const as = [...K.ruang.values()].filter((r) => !r.luar && r.aktif && !r.bebas).sort((x, y) => y.briefing - x.briefing).map((r) => ({ v: r.kode, t: `${r.nama} (${r.kapasitas || "?"})`, ok: coba({ ...p, a: r.kode }) }));
      const pecah = J.opsiPola(b.jenis, b.jenis === "teori" ? b.m.sks_teori : b.m.sks_praktikum, k.pola).filter((x) => x.join() !== k.pola.join());
      atur = `<label>Hari<select data-atur="h" ${mati}>${opsiGrup(hs, String(p.h))}</select></label><label>Jam<select data-atur="s" ${mati}>${opsiGrup(js, String(p.s))}</select></label>
        <label>Ruang<select data-atur="r" ${mati}><option value="">Belum ada</option>${opsiGrup(rs, p.r || "")}</select></label>
        ${b.jenis === "praktikum" ? `<label title="Ruang briefing di jam pertama, sebelum ke laboratorium atau lapangan">Briefing<select data-atur="a" ${mati}><option value="">Tidak pakai</option>${opsiGrup(as, p.a || "")}</select></label>` : ""}
        ${pecah.length && !p.k ? `<label>Pertemuan<select data-pola><option value="">${k.pola.join(" + ")} slot</option>${pecah.map((x) => `<option value="${x.join()}">Ubah ke ${x.join(" + ")}</option>`).join("")}</select></label>` : ""}`;
    }
    el.bar.innerHTML = `<div class="bar-isi"><div class="bar-nama"><i class="contoh ${J.kelasWarna(b.m)}"></i><div><strong>${esc(b.judul)}${esc(namaKet(b))}</strong><small>${b.jenis === "praktikum" ? "Praktikum, " : ""}${b.lama} slot, kuota ${b.kuota}, ${esc(b.dosen.length ? b.dosen.map((d) => { const x = K.dosen.get(d); return `${x.kode} (${x.nama})`; }).join(", ") : k.luar || "belum ada dosen")}${!ubah && p ? `. ${A.HARI[p.h]} ${A.jamBlok(K, b, p)}, ${esc(A.namaRuang(K, p.r))}` : ""}${b.m.bracket ? `. Jadwal pasti FT: ${esc(A.teksBracket(b.m.bracket))}` : ""}</small></div></div>
      ${ubah && !p ? '<p class="bar-petunjuk">Klik sel hijau di papan untuk meletakkannya, atau seret kotaknya.</p>' : ""}
      <div class="bar-atur">${atur}</div>
      <div class="bar-aksi">${ubah && p ? `<button type="button" class="btn-mini" data-aksi="kunci" aria-pressed="${!!p.k}">${p.k ? "Buka kunci" : "Kunci"}</button>${p.k ? "" : '<button type="button" class="btn-mini" data-aksi="lepas">Keluarkan dari papan</button>'}` : ""}<button type="button" class="btn-mini" data-aksi="mk">Atur mata kuliah</button><button type="button" class="btn-hapus" data-aksi="tutup" aria-label="Tutup">&times;</button></div></div>
      ${ms.length ? `<ul class="bar-masalah">${ms.slice(0, 3).map((m) => `<li class="${J.kelasMasalah(m)}">${esc(m.teks)}</li>`).join("")}${ms.length > 3 ? `<li class="lagi">dan ${ms.length - 3} lainnya</li>` : ""}</ul>` : ""}`;
    el.bar.hidden = false; document.body.classList.add("jd-ada-bar");
  }

  /* ------------------------------------------------------------------ ubah posisi + urung/ulang */
  function terapkan(perubahan, { catat = true } = {}) {
    const balik = perubahan.map(([k]) => [k, sim.pos.get(k) || null]);
    perubahan.forEach(([k, p]) => { if (p) sim.pos.set(k, p); else sim.pos.delete(k); });
    if (catat) { T.urung.push([balik, perubahan]); if (T.urung.length > 100) T.urung.shift(); T.ulang = []; }
    J.hitungUlang(sim); J.Antre.catat(sim, perubahan.map(([k]) => k)); J.segarkanLangkah(); gambarSemua();
  }
  const balikkan = (dari, ke, i) => { const x = dari.pop(); if (!x) return; ke.push(x); terapkan(x[i].filter(([k]) => K.blok.has(k)), { catat: false }); };
  const urungkan = () => balikkan(T.urung, T.ulang, 0), ulangi = () => balikkan(T.ulang, T.urung, 1);

  /** Ruang pertama yang cocok dan kosong untuk blok di hari & jam itu (dipakai pada tampilan angkatan/dosen). */
  function usulRuang(b, h, s) {
    // ruang prioritas program ini dulu, ruang umum berikutnya, ruang prioritas program lain paling akhir; lalu yang kapasitasnya paling pas
    const giliran = (r) => (r.briefing ? 3 : r.prioritas ? (r.prioritas.includes(b.m.program) ? 0 : 2) : 1);
    const semua = [...K.ruang.values()].filter((r) => r.aktif), cukup = (r) => r.kapasitas == null || r.kapasitas >= b.kuota, urut = (a, c) => giliran(a) - giliran(c) || (a.kapasitas || 1e6) - (c.kapasitas || 1e6);
    const diLuar = semua.filter((r) => r.gedung === "Luar ruang");
    const calon = A.keLapangan(b) && diLuar.length ? diLuar : b.jenis === "praktikum" ? [...semua.filter((r) => r.kelompok === "lab" && cukup(r)).sort(urut), ...semua.filter((r) => r.luar && r.bebas && /lapangan/i.test(r.nama))]
      : b.m.sglc ? semua.filter((r) => r.luar && cukup(r) && r.gedung !== "Luar ruang").sort((a, c) => a.bebas - c.bebas || urut(a, c))
      : semua.filter((r) => r.kelompok === "kuliah" && cukup(r)).sort(urut);
    const ok = calon.find((r) => !A.cekTaruh(K, sim.pos, b.key, { h, s, r: r.kunci, a: null }, { izin: sim.izinSet }).keras.some((m) => m.jenis === "ruang" || m.jenis === "jatah"));
    return ok ? ok.kunci : null;
  }
  /** Ruang briefing yang kosong di jam pertama praktikum lapangan, atau null. */
  function usulBriefing(b, h, s) {
    const penuh = new Set(); sim.pos.forEach((q, k) => { const c = K.blok.get(k); if (k === b.key || !c || q.h !== h) return; if (q.r && s >= q.s && s < q.s + c.lama) penuh.add(q.r); if (q.a && q.s === s) penuh.add(`D:${q.a}`); });
    const r = [...K.ruang.values()].find((x) => x.briefing && x.aktif && !penuh.has(x.kunci)); return r ? r.kode : null;
  }
  function calonPosisi(b, br, h, s) {
    const lama = sim.pos.get(b.key) || { a: null, k: false }, r = T.tampilan === "ruang" ? br.ruang : lama.h ? lama.r : usulRuang(b, h, s);
    // praktikum yang baru ditaruh di lapangan langsung mendapat ruang briefing; yang sudah punya ikut mencari yang kosong di jam barunya
    const cari = b.jenis === "praktikum" && r && K.ruang.get(r).gedung === "Luar ruang" && (!lama.h || (lama.a && K.ruang.get(`D:${lama.a}`).briefing));
    return { h, s, r, a: cari ? usulBriefing(b, h, s) : lama.a || null, k: false };
  }

  /* warnai sel menurut J.nilai (4 boleh … 1 bentrok, 0 tidak mungkin). Satu sel dinilai dari letak terbaik yang menutupinya. */
  let peta = new Map();
  function warnaiSel(k) {
    const b = K.blok.get(k); peta = new Map(); if (!b) return;
    $$(".mx-baris", el.papan).forEach((tr) => {
      const h = Number(tr.dataset.hari), br = baris.get(tr.dataset.baris), st = new Array(14).fill(0);
      if (T.tampilan !== "ruang" && !br.cocok(b)) { tr.classList.add("bukan"); return; }
      for (let s = 1; s <= 13 - b.lama; s++) {
        if (s <= A.JEDA_SIANG && s + b.lama - 1 > A.JEDA_SIANG) continue;
        st[s] = J.nilai(A.cekTaruh(K, sim.pos, k, calonPosisi(b, br, h, s), { izin: sim.izinSet }));
      }
      peta.set(`${h}|${tr.dataset.baris}`, st);
      $$(".sel", tr).forEach((c) => {
        const x = Number(c.dataset.s); let n = 0;
        for (let s = Math.max(1, x - b.lama + 1); s <= Math.min(x, 13 - b.lama); s++) n = Math.max(n, st[s]);
        c.classList.remove("boleh", "imbau", "hati", "larang"); c.classList.add(J.NILAI[n]);
      });
    });
    el.papan.classList.add("memilih");
  }
  function bersihkanSel() { el.papan.classList.remove("memilih"); $$(".sel", el.papan).forEach((c) => c.classList.remove("boleh", "imbau", "hati", "larang")); $$(".bukan", el.papan).forEach((c) => c.classList.remove("bukan")); const m = $(".mendarat", el.papan); if (m) m.remove(); }
  /** Slot awal terbaik untuk sel yang ditunjuk: utamakan letak menurut pegangan, lalu letak sah terdekat yang menutup sel itu. */
  function slotAwal(b, st, sel, pegang) {
    const ingin = Math.max(1, Math.min(sel - pegang, 13 - b.lama)), tutup = [];
    for (let s = Math.max(1, sel - b.lama + 1); s <= Math.min(sel, 13 - b.lama); s++) tutup.push(s);
    tutup.sort((x, y) => Math.abs(x - ingin) - Math.abs(y - ingin));
    return tutup.find((s) => st[s] >= 2) || (st[ingin] ? ingin : tutup.find((s) => st[s])) || null;
  }
  function tujuan(b, sel, pegang) {
    const tr = sel.parentElement, st = peta.get(`${tr.dataset.hari}|${tr.dataset.baris}`); if (!st) return null;
    const s = slotAwal(b, st, Number(sel.dataset.s), pegang); if (!s) return null;
    return { tr, h: Number(tr.dataset.hari), br: baris.get(tr.dataset.baris), s, nilai: st[s] };
  }

  async function letakkan(b, t) {
    const p = calonPosisi(b, t.br, t.h, t.s), lama = sim.pos.get(b.key), izin = sim.izinSet;
    if (lama && lama.h === p.h && lama.s === p.s && lama.r === p.r) return;
    const c = A.cekTaruh(K, sim.pos, b.key, p, { izin });
    if (!c.keras.length) { terapkan([[b.key, p]]); if (T.tampilan !== "ruang" && !lama && p.r) J.toast(`Diletakkan di ${A.namaRuang(K, p.r)}. Ruang bisa diganti di bar bawah.`); return; }
    // tukar: sasaran ditempati satu kotak sama panjang yang bisa menempati tempat asal
    let tukar = null;
    if (lama) {
      const di = [...sim.pos].filter(([k, q]) => k !== b.key && q.h === p.h && q.s === p.s && q.r === p.r && !q.k && K.blok.has(k) && K.blok.get(k).lama === b.lama);
      if (di.length === 1) {
        const [k2, q] = di[0], p2 = { ...q, h: lama.h, s: lama.s, r: lama.r }, tiru = new Map(sim.pos); tiru.set(b.key, p); tiru.set(k2, p2);
        const bersih = (k, x) => !A.cekTaruh(K, tiru, k, x, { izin }).keras.length;
        if (bersih(b.key, p) && bersih(k2, p2)) tukar = [k2, p2];
      }
    }
    const r = await J.swal({ icon: "warning", title: tukar ? "Tempat ini sudah terisi" : "Bentrok", showCancelButton: true, showDenyButton: true,
      html: `<ul class="jd-alasan">${c.keras.slice(0, 5).map((m) => `<li>${esc(m.teks)}</li>`).join("")}</ul>${tukar ? `<p>${esc(K.blok.get(tukar[0]).judul)} bisa dipindah ke tempat asal ${esc(b.judul)} tanpa bentrok.</p>` : ""}`,
      confirmButtonText: tukar ? "Tukar tempat" : "Cari tempat lain", denyButtonText: "Tetap letakkan", denyButtonColor: "#b45309", cancelButtonText: "Batal", footer: "Yang tetap diletakkan ditandai merah dan harus beres sebelum simulasi difinalkan." });
    if (r.isConfirmed && tukar) { terapkan([[b.key, p], tukar]); J.toast("Kedua kotak ditukar.", "ok"); }
    else if (r.isDenied) terapkan([[b.key, p]]);
    else if (r.isConfirmed) { T.pilih = b.key; gambarSemua(); }
  }

  /* ------------------------------------------------------------------ rangkaian gambar */
  function gambarSemua() {
    const x = el.gulir.scrollLeft, y = el.gulir.scrollTop;
    gambarHari(); gambarPapan(); gambarLaci(); gambarBar(); gambarMasalah();
    if (bisaUbah()) { $("#btnUrung").disabled = !T.urung.length; $("#btnUlang").disabled = !T.ulang.length; }
    el.gulir.scrollLeft = x; el.gulir.scrollTop = y;
  }
  const tipBlok = (k) => {
    const b = K.blok.get(k), p = sim.pos.get(k), kl = K.kelas.get(b.kelas), ms = p ? J.masalahKotak(sim.hasil, k) : [];
    return `<div class="tt-judul">${esc(b.judul)}${esc(namaKet(b))}</div>${p ? `<div><b>Waktu</b>${A.HARI[p.h]}, ${A.jamBlok(K, b, p)}</div><div><b>Ruang</b>${esc(A.namaRuang(K, p.r))}${p.a ? `, briefing di ${esc(p.a)}` : ""}</div>` : ""}<div><b>Kuota</b>${b.kuota}</div><div><b>Dosen</b>${esc(b.dosen.map((d) => K.dosen.get(d).nama).join("; ") || kl.luar || "belum ada")}${b.dosen.length && kl.luar ? `; ${esc(kl.luar)}` : ""}</div>${b.m.bracket ? `<div><b>Jadwal FT</b>${esc(A.teksBracket(b.m.bracket))}</div>` : ""}${ms.slice(0, 3).map((m) => `<div class="tip-${J.kelasMasalah(m)}">${esc(m.teks)}</div>`).join("")}`;
  };

  J.halaman.plot = (root) => {
    sim = J.sim("kuliah"); K = J.K;
    K.kelas.forEach((k) => k.pola.forEach((_, i) => { K.blok.get(`${k.id}:${i + 1}`).bagian = k.pola.length; }));
    if (!K.blok.size) { root.innerHTML = `<div class="jd-pesan"><h2>Belum ada kelas untuk dijadwalkan</h2><p>Impor mata kuliah dari SIPORTO di langkah 1 lebih dahulu.</p><button type="button" class="btn-mini primer besar" data-langkah="mk">Ke langkah 1</button></div>`; return; }
    if (!sim) { root.innerHTML = `${J.htmlSimulasi("kuliah")}<div class="jd-pesan"><h2>Belum ada simulasi</h2><p>${J.ubah ? "Buat simulasi baru untuk mulai meletakkan jadwal." : "Pengelola jadwal belum membuat simulasi."}</p></div>`; return; }
    if (T.simId !== sim.id || T.data !== J.D) { T.urung = []; T.ulang = []; T.pilih = T.simId === sim.id && T.pilih && K.blok.has(T.pilih) ? T.pilih : null; T.simId = sim.id; T.data = J.D; }
    if (T.hari && !hariAda().includes(T.hari)) T.hari = 1;
    root.innerHTML = `${J.htmlSimulasi("kuliah")}
      <div class="jd-alat papan-alat lekat">
        <div class="jd-belah" role="group" aria-label="Susun baris menurut">${[["ruang", "Ruang"], ["angkatan", "Angkatan"], ["dosen", "Dosen"]].map(([k, n]) => `<button type="button" data-tampilan="${k}" class="${T.tampilan === k ? "aktif" : ""}" aria-pressed="${T.tampilan === k}">${n}</button>`).join("")}</div>
        <div class="jd-hari" id="papanHari" role="group" aria-label="Hari"></div>
        <input type="search" id="sorot" placeholder="Sorot mata kuliah atau dosen" value="${esc(T.sorot)}" aria-label="Sorot mata kuliah atau dosen">
        <label class="cek" id="cekSidang" ${T.tampilan === "ruang" ? "" : "hidden"}><input type="checkbox" ${T.sidang ? "checked" : ""}> Ruang sidang</label>
      </div>
      <section class="jd-masalah" id="panelMasalah" aria-label="Daftar masalah" hidden></section>
      <section class="jd-ket" id="panelKet" aria-label="Keterangan papan" ${T.ket ? "" : "hidden"}><ul class="jd-legenda" aria-label="Keterangan warna">${[["k12", "S1 semester 1 dan 2"], ["k34", "S1 semester 3 dan 4"], ["k56", "S1 semester 5 dan 6"], ["k78", "S1 semester 7 dan 8"], ["kiup", "IUP"], ["ks2", "S2"], ["kmbr", "S2 MBR"], ["ks3", "S3"]].filter(([c]) => [...K.blok.values()].some((b) => J.kelasWarna(b.m) === c)).map(([c, n]) => `<li><i class="contoh ${c}"></i>${n}</li>`).join("")}<li><i class="contoh prak k34"></i>Praktikum</li></ul>
        ${bisaUbah() ? "<p>Saat kotak diangkat, sel <i class=\"contoh sel-boleh\"></i> hijau bisa dipakai, <i class=\"contoh sel-imbau\"></i> biru sebaiknya dihindari (imbauan), <i class=\"contoh sel-hati\"></i> kuning perlu diperhatikan, dan <i class=\"contoh sel-larang\"></i> arsir merah bentrok. Urutan mana yang didahulukan diatur di Aturan jadwal. Untuk pindah hari, tahan kotak di atas nama harinya. Klik sebuah kotak untuk mengatur hari, jam, ruang, dan pembagian pertemuannya lewat pilihan di bawah layar.</p>" : ""}</section>
      <div class="jd-papan"><aside class="jd-laci" id="laci" aria-label="Belum dijadwalkan"></aside><div class="jd-gulir" id="gulir" tabindex="-1"><div class="mx" id="papan"></div></div></div>
      <section class="jd-bar" id="barPilih" aria-label="Kotak terpilih" hidden></section>`;
    el = { papan: $("#papan"), gulir: $("#gulir"), laci: $("#laci"), hari: $("#papanHari"), masalah: $("#panelMasalah"), tombolMasalah: $("#btnMasalah"), bar: $("#barPilih") };
    $(".jd-sim-kanan", root).insertAdjacentHTML("beforeend", `<button type="button" class="btn-mini" id="btnMengulang" title="Mata kuliah mana yang masih bisa diulang atau diambil mahasiswa semester lain">Cek mengulang</button><button type="button" class="btn-mini" id="btnKet" aria-controls="panelKet" aria-expanded="${T.ket}">Keterangan</button>`);
    gambarSemua();
    new ResizeObserver(([x]) => root.style.setProperty("--alat", `${x.target.offsetHeight}px`)).observe($(".papan-alat", root));   // baris alat bisa jadi dua baris di layar sempit

    const wadah = $(".jd-papan", root);
    let tabTunda = 0, tabTuju = null;
    geser = J.Geser(wadah, {
      gulir: () => el.gulir, lekat: 110,
      ambil(x, e) {
        if (!bisaUbah() || x.dataset.arah !== undefined) return null;
        const b = K.blok.get(x.dataset.k), p = sim.pos.get(b.key); if (p && p.k) return null;
        const s1 = $(".sel", el.papan), lebar = (s1 ? s1.getBoundingClientRect().width : 80) * b.lama, r = x.getBoundingClientRect();
        return { html: x.outerHTML.replace(/style="[^"]*"/, "").replace("di-laci", ""), lebar, pegang: p ? e.clientX - r.left : lebar / b.lama / 2 };
      },
      mulai(g) { g.b = K.blok.get(g.k); g.slotPegang = Math.min(g.b.lama - 1, Math.floor(g.o.pegang / (g.o.lebar / g.b.lama))); g.el.classList.add("diangkat"); warnaiSel(g.k); wadah.classList.add("menggeser"); },
      gerak(g, x, y) {
        const e = document.elementFromPoint(x, y), sel = e && e.closest(".mx .sel"), tab = e && e.closest("[data-hari-tab]");
        if (tab !== tabTuju) { clearTimeout(tabTunda); tabTuju = tab; if (tab) tabTunda = setTimeout(() => { T.hari = Number(tab.dataset.hariTab); J.simpanLokal("hari", T.hari); gambarHari(); gambarPapan(); warnaiSel(g.k); }, 450); }
        el.laci.classList.toggle("terima", !!(e && e.closest("#laci")) && sim.pos.has(g.k));
        g.laci = !!(e && e.closest("#laci"));
        const t = sel ? tujuan(g.b, sel, g.slotPegang) : null, kunci = t ? `${t.h}|${t.br.kunci}|${t.s}` : "";
        if (kunci === g.kunci) return;
        g.kunci = kunci; g.t = t;
        const m = $(".mendarat", el.papan); if (m) m.remove();
        g.hantu.classList.remove("boleh", "imbau", "hati", "larang"); g.pesan.textContent = "";
        if (!t) return;
        t.tr.insertAdjacentHTML("beforeend", `<i class="mendarat ${J.NILAI[t.nilai]}" style="grid-column:${kol(t.s)} / ${kol(t.s + g.b.lama - 1) + 1};grid-row:1 / -1"></i>`);
        g.hantu.classList.add(J.NILAI[t.nilai]);
        const q = calonPosisi(g.b, t.br, t.h, t.s), c = A.cekTaruh(K, sim.pos, g.k, q, { izin: sim.izinSet }), xs = [c.keras, c.lunak, c.imbauan].find((x) => x.length) || [], a = xs[0], n = xs.length;
        g.pesan.textContent = `${A.HARI[t.h]} ${A.jamBlok(K, g.b, q)}${a ? `. ${a.teks}${n > 1 ? ` (+${n - 1})` : ""}` : ""}`;
      },
      lepas(g) {
        if (g.laci) { if (sim.pos.has(g.k)) terapkan([[g.k, null]]); } else if (g.t) letakkan(g.b, g.t);
      },
      selesai(g) { clearTimeout(tabTunda); tabTuju = null; wadah.classList.remove("menggeser"); el.laci.classList.remove("terima"); g.el.classList.remove("diangkat"); bersihkanSel(); if (bisaPindah(T.pilih)) warnaiSel(T.pilih); },
    });
    // tab hari ada di luar wadah papan, tetapi tetap jadi sasaran saat menggeser
    wadah.addEventListener("click", (e) => {
      if (J.baruGeser) return;
      if (e.target.closest("[data-aksi=ruang]")) { J.halaman.ruangLuar(); return; }
      const x = e.target.closest("[data-k]"), sel = e.target.closest(".mx .sel");
      if (x) { T.pilih = T.pilih === x.dataset.k ? null : x.dataset.k; J.tipTutup(); gambarSemua(); return; }
      if (sel && T.pilih && bisaUbah()) { const b = K.blok.get(T.pilih), p = sim.pos.get(T.pilih), t = !(p && p.k) && tujuan(b, sel, 0); if (t) { letakkan(b, t); return; } }
      if (T.pilih && !e.target.closest("#laci")) { T.pilih = null; gambarSemua(); }
    });
    wadah.addEventListener("keydown", (e) => {
      const x = e.target.closest("[data-k]"); if (!x) return;
      if (e.key === "Enter" || e.key === " ") { e.preventDefault(); T.pilih = x.dataset.k; gambarSemua(); const s = $("select", el.bar); if (s) s.focus(); }
    });
    wadah.addEventListener("change", (e) => { if (e.target.id === "laciKohor") { T.kohor = e.target.value; gambarLaci(); } });
    J.hidupkanLaci(el.laci, () => ({ sim, letak: sim.pos, semua: [...K.blok.keys()], nama: (k) => K.blok.get(k).judul, pasang: terapkan }));
    wadah.addEventListener("pointerover", (e) => { const x = e.target.closest("[data-k]"); if (x && x.dataset.k !== T.pilih && e.pointerType === "mouse" && !document.body.classList.contains("jd-geser")) J.tipTampil(tipBlok(x.dataset.k), e.clientX, e.clientY); });
    wadah.addEventListener("pointerout", (e) => { if (e.target.closest("[data-k]")) J.tipTutup(); });
    $(".papan-alat", root).addEventListener("click", (e) => {
      const t = e.target.closest("[data-tampilan]"), h = e.target.closest("[data-hari-tab]");
      if (t) { T.tampilan = t.dataset.tampilan; J.simpanLokal("tampilan", T.tampilan); $$("[data-tampilan]", root).forEach((b) => { const on = b === t; if (b.matches("button")) { b.classList.toggle("aktif", on); b.setAttribute("aria-pressed", on); } }); $("#cekSidang").hidden = T.tampilan !== "ruang"; gambarSemua(); el.gulir.scrollTop = 0; }
      else if (h) { T.hari = Number(h.dataset.hariTab); J.simpanLokal("hari", T.hari); gambarSemua(); el.gulir.scrollTop = 0; }
    });
    $(".jd-sim", root).addEventListener("click", (e) => {
      if (e.target.closest("#btnUrung")) urungkan(); else if (e.target.closest("#btnUlang")) ulangi();
      else if (e.target.closest("#btnMasalah")) { T.masalah = !T.masalah; gambarMasalah(); }
      else if (e.target.closest("#btnMengulang")) J.halaman.mengulang(sim, lihatBlok);
      else if (e.target.closest("#btnKet")) { T.ket = !T.ket; J.simpanLokal("ket", T.ket); $("#panelKet").hidden = !T.ket; $("#btnKet").setAttribute("aria-expanded", String(T.ket)); }
    });
    $("#sorot").addEventListener("input", (e) => { T.sorot = e.target.value.trim().toLowerCase(); gambarPapan(); gambarLaci(); });
    $("#cekSidang input").addEventListener("change", (e) => { T.sidang = e.target.checked; J.simpanLokal("sidang", T.sidang); gambarPapan(); });
    el.masalah.addEventListener("click", async (e) => { if (await J.aksiMasalah(e, sim, lihatBlok)) { J.segarkanLangkah(); gambarSemua(); } });
    el.bar.addEventListener("click", (e) => {
      const a = e.target.closest("[data-aksi]"); if (!a) return;
      const k = T.pilih, p = sim.pos.get(k);
      if (a.dataset.aksi === "tutup") { T.pilih = null; gambarSemua(); }
      else if (a.dataset.aksi === "lepas") { terapkan([[k, null]]); }
      else if (a.dataset.aksi === "kunci") terapkan([[k, { ...p, k: !p.k }]]);
      else if (a.dataset.aksi === "mk") J.halaman.editorMk(K.blok.get(k).mk);
    });
    el.bar.addEventListener("change", async (e) => {
      const f = e.target.dataset.atur, k = T.pilih, p = sim.pos.get(k), b = K.blok.get(k);
      if (e.target.dataset.pola !== undefined && e.target.value) {
        await J.Antre.tuntas();
        if (await J.panggil("jd_atur_kelas", { p_ids: [b.kelas], p: { pola: e.target.value.split(",").map(Number) } }, `Pertemuan ${b.judul} menjadi ${e.target.value.split(",").join(" + ")} slot.`)) await J.muat();
        return;
      }
      if (!f || !p) return;
      const v = e.target.value, q = { ...p, [f]: f === "h" || f === "s" ? Number(v) : v || null };
      terapkan([[k, q]]);
      if (T.hari && q.h !== T.hari) { T.hari = q.h; J.simpanLokal("hari", q.h); gambarSemua(); }
    });
  };
  J.halaman.bersih = () => { if (geser) geser.batal(); J.tipTutup(); document.body.classList.remove("jd-ada-bar"); };
  document.addEventListener("keydown", (e) => {
    if (!J.D || !sim || J.rute.tab !== "kuliah" || J.rute.langkah !== "plot" || $("#modalUtama").classList.contains("buka") || Swal.isVisible() || /^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName)) return;
    const c = e.ctrlKey || e.metaKey, t = e.key.toLowerCase();
    if (c && t === "z" && !e.shiftKey) { e.preventDefault(); urungkan(); } else if (c && (t === "y" || (t === "z" && e.shiftKey))) { e.preventDefault(); ulangi(); }
    else if (e.key === "Escape" && T.pilih) { T.pilih = null; gambarSemua(); }
    else if ((e.key === "Delete" || e.key === "Backspace") && T.pilih && bisaUbah() && sim.pos.has(T.pilih) && !sim.pos.get(T.pilih).k) { e.preventDefault(); terapkan([[T.pilih, null]]); }
  });
  J.usulRuang = usulRuang;
})();
