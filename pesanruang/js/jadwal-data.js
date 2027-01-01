/* ==========================================================================
   Simulasi Jadwal — langkah 1: kalender semester, impor MK dari SIPORTO, kelas, kuota, dosen, ruang luar departemen
   Nama & kode MK selalu dibaca dari SIPORTO, kode dosen dari Pengguna & Akses; di sini hanya pengaturan jadwalnya.
   ========================================================================== */
(function () {
  "use strict";
  const J = window.Jadwal, A = window.JadwalAturan, U = window.PR;
  const { esc, iso, dariIso, tambahHari, seninDari } = U;
  const { $, $$ } = J;
  const isoHari = (d) => ((d.getDay() + 6) % 7) + 1;                         // 1 Senin … 7 Minggu

  /* ================================================================== kalender semester */
  const labelSemester = (kode) => { const a = Number(kode.slice(0, 4)); return `${kode.endsWith("-2") ? "Genap" : "Gasal"} ${a}/${a + 1}`; };
  /** Tanggal bawaan semester yang belum punya kalender: kuliah ± 16 minggu, UTS minggu ke-8 dan 9, UAS dua minggu setelahnya. */
  function kalenderBawaan(kode) {
    if (J.D.usulan.kode === kode) return { ...J.D.usulan };
    const a = Number(kode.slice(0, 4)), genap = kode.endsWith("-2");
    const mulai = seninDari(tambahHari(new Date(genap ? a + 1 : a, genap ? 1 : 7, genap ? 8 : 16), 6)), selesai = tambahHari(mulai, (genap ? 16 : 15) * 7 + 4);
    return turunan({ kuliah_mulai: iso(mulai), kuliah_selesai: iso(selesai) });
  }
  function turunan(k) {
    const s = seninDari(dariIso(k.kuliah_mulai)), u = tambahHari(seninDari(dariIso(k.kuliah_selesai)), 7);
    return { ...k, uts_mulai: iso(tambahHari(s, 49)), uts_selesai: iso(tambahHari(s, 60)), uas_mulai: iso(u), uas_selesai: iso(tambahHari(u, 11)) };
  }
  const MASA = [["kuliah", "Masa kuliah", "Minggu pertama sampai minggu terakhir kuliah"], ["uts", "UTS", "Dua minggu, tidak ada kuliah"], ["uas", "UAS", "Dua minggu setelah kuliah berakhir"]];

  /** Semester baru dipilih bebas: Gasal/Genap + tahun ajaran, bukan dari daftar. Batas bawahnya semester yang sedang berjalan di SIPORTO. */
  function formKalender(k, baru) {
    const tahun = Number(k.kode.slice(0, 4));
    return `<form id="fKal" class="jd-form" novalidate>
      ${baru ? `<div class="jd-pilih-sem"><div class="form-group"><span class="judul" id="kalSmt">Semester</span><div class="jd-belah" role="radiogroup" aria-labelledby="kalSmt">${[["1", "Gasal"], ["2", "Genap"]].map(([v, n]) => `<label><input type="radio" name="smt" value="${v}" ${k.kode.endsWith(`-${v}`) ? "checked" : ""}>${n}</label>`).join("")}</div></div>
        <div class="form-group"><label for="kalTahun">Tahun ajaran</label><span class="jd-ta"><input type="number" id="kalTahun" min="${J.D.semester_siporto.slice(0, 4)}" max="2099" step="1" value="${tahun}"><span>/ <b id="kalTahun2">${tahun + 1}</b></span></span></div></div>
      <p class="jd-hitung warn" id="kalSemPesan" role="status" hidden></p>` : ""}
      <div id="kalIsi">
      <div class="jd-masa">${MASA.map(([id, nama, ket]) => `<fieldset><legend>${nama}</legend><p>${ket}</p>
        <label>Mulai<input type="date" name="${id}_mulai" value="${k[`${id}_mulai`]}" required></label>
        <label>Selesai<input type="date" name="${id}_selesai" value="${k[`${id}_selesai`]}" required></label></fieldset>`).join("")}</div>
      <p class="jd-hitung" id="kalHitung" role="status"></p>
      <fieldset class="jd-libur"><legend>Hari tanpa kuliah dan ujian</legend>
        <p>Diambil dari kalender libur nasional. Hapus centang bila tetap ada kegiatan, tambahkan libur fakultas bila ada.</p>
        <div id="kalLibur" class="jd-libur-isi"><span class="muted">Memuat kalender libur nasional…</span></div>
        ${J.ubah ? `<div class="jd-tambah-libur"><input type="date" id="liburTgl" aria-label="Tanggal libur tambahan"><input type="text" id="liburKet" maxlength="100" placeholder="Keterangan, mis. Dies Natalis" aria-label="Keterangan libur"><button type="button" class="btn-mini" id="liburTambah">Tambah</button></div>` : ""}</fieldset>
      <div class="jd-cek-baris"><label class="cek"><input type="checkbox" name="jumat_tutup" ${k.jumat_tutup === false ? "" : "checked"}> Jumat 11.30–12.20 tidak dipakai (salat Jumat)</label>
        <label class="cek"><input type="checkbox" name="sabtu" ${k.sabtu ? "checked" : ""}> Sabtu bisa dipakai kuliah</label></div>
      </div>
      ${J.ubah ? `<div class="jd-kaki-form">${baru ? "" : '<button type="button" class="btn-mini bahaya" id="kalHapus">Hapus semester ini</button>'}<button type="submit" class="btn-mini primer besar">${baru ? `Siapkan ${labelSemester(k.kode)}` : "Simpan kalender"}</button></div>` : ""}
    </form>`;
  }

  async function hidupkanKalender(wadah, k, baru, selesai) {
    const f = $("#fKal", wadah), nilai = () => Object.fromEntries(MASA.flatMap(([id]) => [`${id}_mulai`, `${id}_selesai`]).map((n) => [n, f.elements[n].value]));
    const tanpaLibur = (v) => (!nasional || Object.keys(nasional).some((t) => t >= v.kuliah_mulai && t <= v.uas_selesai) ? "Tidak ada hari libur pada rentang ini."
      : Object.keys(nasional).length ? `Libur nasional ${v.kuliah_mulai.slice(0, 4)} belum tersedia. Tambahkan liburnya di bawah, atau buka lagi Kalender semester setelah tanggalnya diumumkan.`
      : "Kalender libur nasional tidak bisa dimuat. Tambahkan liburnya di bawah.");
    let kode = k.kode, libur = new Map((k.libur || []).map((l) => [l.t, { k: l.k, pakai: true }])), nasional = null;
    if (!J.ubah) $$("input, select", f).forEach((x) => { x.disabled = true; });
    const gambarLibur = () => {
      const v = nilai(), xs = [...libur].filter(([t]) => t >= v.kuliah_mulai && t <= v.uas_selesai && dariIso(t).getDay() !== 0).sort((a, b) => (a[0] < b[0] ? -1 : 1));
      $("#kalLibur", f).innerHTML = xs.map(([t, l]) => `<label class="cek"><input type="checkbox" data-libur="${t}" ${l.pakai ? "checked" : ""} ${J.ubah ? "" : "disabled"}><span><b>${esc(J.hariTgl(t))}</b> ${esc(l.k)}</span></label>`).join("") || `<span class="muted">${tanpaLibur(v)}</span>`;
      hitung();
    };
    const hitung = () => {
      const v = nilai(), el = $("#kalHitung", f);
      if (Object.values(v).some((x) => !x)) { el.textContent = "Lengkapi semua tanggal."; return; }
      const senin = seninDari(dariIso(v.kuliah_mulai)), ke = (t) => Math.floor((seninDari(dariIso(t)) - senin) / 6048e5 + 0.5) + 1, tutup = new Set([...libur].filter(([, l]) => l.pakai).map(([t]) => t));
      const per = [0, 0, 0, 0, 0, 0]; for (let d = dariIso(v.kuliah_mulai); iso(d) <= v.kuliah_selesai; d = tambahHari(d, 1)) { const t = iso(d); if (isoHari(d) <= 5 && !(t >= v.uts_mulai && t <= v.uts_selesai) && !tutup.has(t)) per[isoHari(d)]++; }
      const n = per.slice(1), a = Math.min(...n), b = Math.max(...n), pendek = n.map((x, i) => (x === a ? A.HARI[i + 1] : "")).filter(Boolean);
      el.textContent = `UTS jatuh di minggu ke-${ke(v.uts_mulai)}${ke(v.uts_selesai) > ke(v.uts_mulai) ? ` dan ${ke(v.uts_selesai)}` : ""}. Tiap mata kuliah mendapat ${a === b ? a : `${a} sampai ${b}`} pertemuan${a < b ? ` (paling sedikit ${pendek.join(", ")} karena hari libur)` : ""}.`;
    };
    gambarLibur();
    U.libur().then((d) => {
      nasional = d || {};
      if (!document.contains(f)) return;
      const belum = baru || (J.ubah && !(k.libur || []).some((l) => nasional[l.t] && nasional[l.t].holiday === true));   // semester baru, atau disiapkan sebelum libur nasionalnya diumumkan
      const isi = () => { const v = nilai(); Object.keys(nasional).forEach((t) => { if (t >= v.kuliah_mulai && t <= v.uas_selesai && nasional[t].holiday === true && dariIso(t).getDay() !== 0 && !libur.has(t)) libur.set(t, { k: U.namaLibur(nasional, t), pakai: belum || t < k.kuliah_mulai || t > k.uas_selesai }); }); };   // semester lama: hanya libur di luar rentang tersimpan yang dicentang otomatis
      isi(); gambarLibur();
      MASA.forEach(([id]) => ["mulai", "selesai"].forEach((x) => f.elements[`${id}_${x}`].addEventListener("change", () => { isi(); gambarLibur(); })));
    });
    f.addEventListener("change", (e) => {
      if (e.target.dataset.libur) { libur.get(e.target.dataset.libur).pakai = e.target.checked; hitung(); }
      if (e.target.name === "smt" || e.target.id === "kalTahun") gantiSemester(true);
      if (["kuliah_mulai", "kuliah_selesai"].includes(e.target.name) && baru && e.target.value) { const t = turunan(nilai()); ["uts_mulai", "uts_selesai", "uas_mulai", "uas_selesai"].forEach((n) => { f.elements[n].value = t[n]; }); gambarLibur(); }
    });
    /** Semester atau tahun diganti: tanggal bawaan dan hari liburnya ikut berganti. Selama tahunnya masih diketik, pesannya ditahan dulu. */
    function gantiSemester(selesaiKetik) {
      const tahun = $("#kalTahun", f).value.trim(), pilih = `${tahun}-${$("[name=smt]:checked", f).value}`, tolak = tolakSemester(tahun, pilih), pesan = $("#kalSemPesan", f), kirim = $("button[type=submit]", f);
      if (TAHUN.test(tahun)) $("#kalTahun2", f).textContent = Number(tahun) + 1;
      pesan.hidden = !tolak || (!selesaiKetik && tahun.length < 4);
      pesan.innerHTML = `${esc(tolak)}${sudahAda(pilih) ? ' <button type="button" class="tautan" data-buka-sem>Buka semester ini</button>' : ""}`;
      kirim.disabled = !!tolak; kirim.textContent = `Siapkan ${tolak ? "semester" : labelSemester(pilih)}`;
      $("#kalIsi", f).inert = !pesan.hidden;
      if (tolak || pilih === kode) return;
      kode = pilih;
      const b = kalenderBawaan(kode); MASA.forEach(([id]) => ["mulai", "selesai"].forEach((x) => { f.elements[`${id}_${x}`].value = b[`${id}_${x}`]; }));
      libur = new Map(); f.elements.kuliah_mulai.dispatchEvent(new Event("change", { bubbles: true })); gambarLibur();
    }
    if (!J.ubah) return;
    if (baru) {
      $("#kalTahun", f).addEventListener("input", (e) => { if (e.target.value.length > 4) e.target.value = e.target.value.slice(0, 4); gantiSemester(false); });   // "2026/2027" dibaca 2026
      $("#kalTahun", f).addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); gantiSemester(true); } });   // Enter di kolom tahun belum berarti "siapkan"
      $("#kalSemPesan", f).addEventListener("click", (e) => { if (e.target.closest("[data-buka-sem]")) selesai(`${$("#kalTahun", f).value.trim()}-${$("[name=smt]:checked", f).value}`); });
    }
    $("#liburTambah", f).addEventListener("click", () => {
      const t = $("#liburTgl", f).value, ket = $("#liburKet", f).value.trim(), v = nilai();
      if (!t) { J.toast("Isi tanggal liburnya.", "bad"); return; }
      if (t < v.kuliah_mulai || t > v.uas_selesai || dariIso(t).getDay() === 0) { J.toast(`${J.hariTgl(t)} di luar hari kuliah dan ujian semester ini.`, "bad"); return; }
      libur.set(t, { k: ket || "Libur", pakai: true }); $("#liburTgl", f).value = ""; $("#liburKet", f).value = ""; gambarLibur();
    });
    f.addEventListener("submit", async (e) => {
      e.preventDefault();
      const v = nilai();
      if (Object.values(v).some((x) => !x)) { J.toast("Lengkapi semua tanggal.", "bad"); return; }
      const p = { ...v, sabtu: f.elements.sabtu.checked, jumat_tutup: f.elements.jumat_tutup.checked,
        libur: [...libur].filter(([t, l]) => l.pakai && t >= v.kuliah_mulai && t <= v.uas_selesai).map(([t, l]) => ({ t, k: l.k })) };
      if (await J.panggil("jd_simpan_semester", { p_kode: kode, p }, baru ? `${labelSemester(kode)} siap dijadwalkan.` : "Kalender semester disimpan.")) selesai(kode);
    });
    const h = $("#kalHapus", f);
    if (h) h.addEventListener("click", async () => {
      if (await J.tanya(`Hapus ${esc(k.label)}?`, "Semua mata kuliah, kelas, dosen, dan simulasi semester ini di Simulasi Jadwal ikut terhapus. Data SIPORTO tidak terpengaruh.", "Hapus semester", true)
          && await J.panggil("jd_hapus_semester", { p_kode: k.kode }, `${k.label} dihapus.`)) { J.tutupModal(); J.D.semester = null; J.pilihan = {}; await J.muat(); }
    });
  }
  const TAHUN = /^20\d\d$/, sudahAda = (kode) => J.D.daftar.some((s) => s.kode === kode);
  const berikutnya = (kode) => (kode.endsWith("-1") ? `${kode.slice(0, 4)}-2` : `${Number(kode.slice(0, 4)) + 1}-1`);
  /** Usulan awal: semester setelah yang sedang berjalan; bila sudah disiapkan, yang berikutnya lagi. */
  const kodeBaru = () => { let x = J.D.usulan.kode; while (sudahAda(x)) x = berikutnya(x); return x; };
  /** Alasan sebuah semester tidak bisa disiapkan, atau "". Semester yang sudah lewat tidak perlu dijadwalkan lagi (keputusan 1 Jan 2027). */
  const tolakSemester = (tahun, kode) => (!TAHUN.test(tahun) ? "Tulis tahun ajaran dengan empat angka, mis. 2027." : sudahAda(kode) ? `${labelSemester(kode)} sudah disiapkan.`
    : kode < J.D.semester_siporto ? `${labelSemester(kode)} sudah lewat. Pilih semester yang sedang berjalan atau yang akan datang.` : "");

  J.halaman.awal = (root) => {
    if (!J.ubah) { root.innerHTML = '<div class="jd-pesan"><h2>Belum ada semester yang dijadwalkan</h2><p>Pengelola jadwal belum menyiapkan semester.</p></div>'; return; }
    const kode = kodeBaru(), k = { ...kalenderBawaan(kode), kode };
    root.innerHTML = `<section class="jd-awal"><h2>Siapkan semester yang akan dijadwalkan</h2>
      <p>Mulai dari kalendernya. Tanggal ini menentukan minggu mana saja jadwal final nanti muncul sebagai agenda berulang di Pesan Ruang.</p>${formKalender(k, true)}</section>`;
    hidupkanKalender(root, k, true, async (x) => { J.ke({ tab: "kuliah", langkah: "mk" }); await J.muat(x); });
  };
  J.halaman.kalender = (baru) => {
    if (baru) {
      const kode = kodeBaru(), k = { ...kalenderBawaan(kode), kode };
      hidupkanKalender(J.modal("Siapkan semester lain", formKalender(k, true)), k, true, async (x) => { J.tutupModal(); J.pilihan = {}; await J.muat(x); });
    } else {
      const c = J.D.semester, k = { ...c, jumat_tutup: c.slot_tutup.includes(506) };
      hidupkanKalender(J.modal(`Kalender ${c.label}`, formKalender(k, false)), k, false, async () => { J.tutupModal(); await J.muat(); });
    }
  };

  /* ================================================================== isian kode dosen dengan saran */
  /** "clv/hst" → { ids, salah }. Dosen tanpa kode (purnatugas) dikenali dari nama depannya. */
  function bacaDosen(teks) {
    const ids = [], salah = [];
    String(teks).split(/[/,;+&\s]+/).filter(Boolean).forEach((t) => {
      const d = J.D.dosen.find((x) => x.kode.toLowerCase() === t.toLowerCase());
      if (!d) salah.push(t); else if (!ids.includes(d.id)) ids.push(d.id);
    });
    return { ids, salah };
  }
  const Saran = {
    el: null, pilih: 0, xs: [],
    tampil(input) {
      this.el = input;
      const teks = input.value, akhir = teks.split(/[/,;+&\s]+/).pop().toLowerCase(), sudah = new Set(bacaDosen(teks.slice(0, teks.length - akhir.length)).ids);
      this.xs = J.D.dosen.filter((d) => !sudah.has(d.id) && (!akhir || d.kode.toLowerCase().startsWith(akhir) || d.nama.toLowerCase().includes(akhir))).sort((a, b) => b.kode.toLowerCase().startsWith(akhir) - a.kode.toLowerCase().startsWith(akhir)).slice(0, 8);
      const box = $("#saranDosen");
      if (!this.xs.length || (akhir && this.xs.length === 1 && this.xs[0].kode.toLowerCase() === akhir)) { this.tutup(); return; }
      this.pilih = akhir ? 0 : -1;
      box.innerHTML = this.xs.map((d, i) => `<div role="option" data-i="${i}" class="${i === this.pilih ? "aktif" : ""}" aria-selected="${i === this.pilih}"><b>${esc(d.kode)}</b><span>${esc(d.nama)}${d.status !== "Aktif" ? ` <em>${esc(d.status)}</em>` : ""}</span></div>`).join("");
      box.hidden = false;
      const r = input.getBoundingClientRect(), tinggi = box.offsetHeight;
      box.style.left = `${Math.min(r.left, innerWidth - box.offsetWidth - 8)}px`;
      box.style.top = `${r.bottom + tinggi + 6 > innerHeight && r.top > tinggi ? r.top - tinggi - 4 : r.bottom + 4}px`;
    },
    tutup() { $("#saranDosen").hidden = true; },
    ambil(i) {
      const d = this.xs[i], el = this.el; if (!d || !el) return;
      el.value = el.value.replace(/[^/,;+&\s]*$/, "") + d.kode + "/";
      el.focus(); this.tampil(el);
    },
    tombol(e) {
      if ($("#saranDosen").hidden) return false;
      if (e.key === "ArrowDown" || e.key === "ArrowUp") { this.pilih = (this.pilih + (e.key === "ArrowDown" ? 1 : -1) + this.xs.length) % this.xs.length; $$("#saranDosen [data-i]").forEach((x, i) => x.classList.toggle("aktif", i === this.pilih)); e.preventDefault(); return true; }
      if ((e.key === "Enter" || e.key === "Tab") && this.pilih >= 0 && this.el.value.split(/[/,;+&\s]+/).pop()) { this.ambil(this.pilih); e.preventDefault(); return true; }
      if (e.key === "Escape") { this.tutup(); e.stopPropagation(); return true; }
      return false;
    },
  };
  document.addEventListener("focusin", (e) => { if (e.target.matches && e.target.matches("input.dosen")) Saran.tampil(e.target); });
  document.addEventListener("input", (e) => { if (e.target.matches("input.dosen")) { e.target.classList.remove("salah"); Saran.tampil(e.target); } });
  document.addEventListener("focusout", (e) => { if (e.target.matches && e.target.matches("input.dosen")) setTimeout(() => { if (document.activeElement !== e.target) { Saran.tutup(); e.target.value = e.target.value.replace(/[/,;+&\s]+$/, ""); } }, 120); });
  document.addEventListener("mousedown", (e) => { const o = e.target.closest("#saranDosen [data-i]"); if (o) { e.preventDefault(); Saran.ambil(Number(o.dataset.i)); } });
  document.addEventListener("keydown", (e) => {
    if (!e.target.matches || !e.target.matches("input.dosen")) return;
    if (Saran.tombol(e)) return;
    if (e.key === "Enter") { e.preventDefault(); e.target.value = e.target.value.replace(/[/,;+&\s]+$/, ""); e.target.dispatchEvent(new Event("change", { bubbles: true })); Saran.tutup(); }
  }, true);

  /* ================================================================== tabel mata kuliah */
  const saring = { program: "", cari: "", tanpaDosen: false, pilih: new Set() };
  const teksPola = (pola) => pola.join(" + ");
  function opsiPola(jenis, sks, kini) {
    const P = { teori: { 1: [[1]], 2: [[2], [1, 1]], 3: [[2, 1], [3], [1, 1, 1]], 4: [[2, 2], [4], [3, 1], [2, 1, 1]], 5: [[3, 2], [2, 2, 1]], 6: [[3, 3], [2, 2, 2]] }, praktikum: { 1: [[3], [2], [4]], 2: [[3, 3], [6], [3]], 3: [[3, 3, 3], [3, 3]] } };
    const xs = (P[jenis][sks] || [kini]).slice();
    if (kini && !xs.some((x) => x.join() === kini.join())) xs.push(kini);
    return xs;
  }
  J.opsiPola = opsiPola;
  const htmlPola = (jenis, sks, kini, atribut) => `<select ${atribut}>${opsiPola(jenis, sks, kini).map((x) => `<option value="${x.join()}"${kini && x.join() === kini.join() ? " selected" : ""}>${teksPola(x)}</option>`).join("")}</select>`;

  function kelompokKelas(m) {
    const out = [];
    J.D.kelas.filter((k) => k.mk === m.id).sort((a, b) => (a.jenis === b.jenis ? (a.label < b.label ? -1 : 1) : a.jenis === "teori" ? -1 : 1)).forEach((k) => {
      const kunci = JSON.stringify([k.jenis, k.kuota, k.pola, k.dosen, k.luar, k.peserta]), g = out.find((x) => x.kunci === kunci);
      if (g) g.kelas.push(k); else out.push({ kunci, kelas: [k] });
    });
    return out.map((g) => ({ ...g.kelas[0], ids: g.kelas.map((k) => k.id), labels: g.kelas.map((k) => k.label) }));
  }
  const cocok = (m) => {
    if (saring.program && m.program !== saring.program) return false;
    const ks = J.D.kelas.filter((k) => k.mk === m.id);
    if (saring.tanpaDosen && !ks.some((k) => !k.dosen.length && !k.luar)) return false;
    if (!saring.cari) return true;
    return `${m.nama} ${m.kode} ${ks.map((k) => J.kodeDosen(k.dosen)).join(" ")}`.toLowerCase().includes(saring.cari);
  };
  function htmlMk(m) {
    const gs = kelompokKelas(m), n = gs.length, mati = J.ubah ? "" : "disabled";
    return gs.map((g, i) => `<tr data-mk="${m.id}" class="${i ? "lanjut" : ""}${saring.pilih.has(m.id) ? " terpilih" : ""}">
      ${i ? "" : `${J.ubah ? `<td rowspan="${n}" class="c"><input type="checkbox" data-pilih="${m.id}" ${saring.pilih.has(m.id) ? "checked" : ""} aria-label="Pilih ${esc(m.nama)}"></td>` : ""}
      <td rowspan="${n}" class="nama"><strong>${esc(m.nama)}</strong><small>${esc(m.kode)}, ${m.sks_praktikum ? (m.sks_teori ? `${m.sks_teori} SKS teori + ${m.sks_praktikum} SKS praktikum` : `${m.sks_praktikum} SKS praktikum`) : `${m.sks_teori} SKS`}${m.ujian ? "" : ", tanpa ujian"}</small>${m.bracket ? `<small class="ft">Jadwal pasti FT: ${esc(A.teksBracket(m.bracket))}</small>` : ""}${m.sglc && m.sks_teori ? '<small class="ft">Kuliah di SGLC</small>' : ""}${m.catatan ? `<small class="cat">${esc(m.catatan)}</small>` : ""}</td>
      <td rowspan="${n}"><span class="badge ${m.sifat === "W" ? "" : "dim"}">${J.SIFAT[m.sifat]}</span></td>`}
      <td class="kls"><b>${esc(g.labels.join(", "))}</b>${g.jenis === "praktikum" ? "<small>Praktikum</small>" : m.sks_praktikum ? "<small>Teori</small>" : ""}</td>
      <td><input type="number" class="kuota" min="1" max="1000" value="${g.kuota}" data-ids="${g.ids}" aria-label="Kuota ${esc(m.nama)} ${esc(g.labels.join(", "))}" ${mati}></td>
      <td>${htmlPola(g.jenis, g.jenis === "teori" ? m.sks_teori : m.sks_praktikum, g.pola, `class="pola" data-ids="${g.ids}" aria-label="Pembagian pertemuan ${esc(m.nama)}" ${mati}`)}</td>
      <td class="dos"><input type="text" class="dosen" value="${esc(J.kodeDosen(g.dosen))}" data-ids="${g.ids}" placeholder="${g.luar ? "" : "Ketik kode, mis. CLV/HST"}" autocomplete="off" spellcheck="false" aria-label="Dosen ${esc(m.nama)} ${esc(g.labels.join(", "))}" ${mati}>${g.luar ? `<span class="luar">${g.dosen.length ? "+ " : ""}${esc(g.luar)}</span>` : ""}</td>
      ${i ? "" : `<td rowspan="${n}" class="aksi"><button type="button" class="btn-mini" data-atur="${m.id}">${J.ubah ? "Atur" : "Lihat"}</button></td>`}</tr>`).join("");
  }
  function isiTabel() {
    const grup = new Map();
    J.D.mk.filter(cocok).forEach((m) => { const g = A.kohorMk(m); if (!grup.has(g)) grup.set(g, []); grup.get(g).push(m); });
    const urut = [...grup.values()].sort((a, b) => A.PROGRAM.indexOf(a[0].program) - A.PROGRAM.indexOf(b[0].program) || (a[0].ke || 99) - (b[0].ke || 99));
    const t = $("#tabelMk"); if (!t) return;
    $$("tbody", t).forEach((x) => x.remove());
    t.insertAdjacentHTML("beforeend", urut.map((ms) => `<tbody><tr class="kohor"><th colspan="8" scope="rowgroup"><i class="contoh ${J.kelasWarna(ms[0])}"></i>${esc(`${J.PROGRAM[ms[0].program]}${ms[0].ke ? ` semester ${ms[0].ke}` : ""}`)}<small>${ms.length} mata kuliah</small></th></tr>${ms.map(htmlMk).join("")}</tbody>`).join("") || `<tbody><tr><td colspan="8" class="kosong">Tidak ada mata kuliah yang cocok dengan saringan.</td></tr></tbody>`);
    ringkasPilih();
  }
  function ringkasPilih() {
    const b = $("#mkTerpilih"); if (!b) return;
    [...saring.pilih].forEach((id) => { if (!J.K.mk.has(id)) saring.pilih.delete(id); });
    b.hidden = !saring.pilih.size;
    $("span", b).textContent = `${saring.pilih.size} mata kuliah dipilih`;
  }
  J.halaman.mk = (root) => {
    const D = J.D;
    if (!D.mk.length) {
      root.innerHTML = `<div class="jd-pesan"><h2>Impor mata kuliah ${esc(D.semester.label)}</h2><p>Mata kuliah diambil dari SIPORTO. Jumlah kelas, kuota, dan dosennya terisi otomatis, lalu bisa diubah satu per satu.</p>${J.ubah ? '<button type="button" class="btn-mini primer besar" id="btnImpor">Impor dari SIPORTO</button>' : ""}${J.ubah && J.semesterLain().length ? ' <button type="button" class="btn-mini besar" id="btnAmbil">Ambil dari semester lain</button>' : ""}</div>`;
      if (J.ubah) $("#btnImpor").addEventListener("click", bukaImpor);
      if ($("#btnAmbil")) $("#btnAmbil").addEventListener("click", () => J.halaman.ambil("kuliah"));
      return;
    }
    const jumlah = (p) => D.mk.filter((m) => !p || m.program === p).length, tanpa = D.kelas.filter((k) => !k.dosen.length && !k.luar).length;
    if (!tanpa) saring.tanpaDosen = false;
    root.innerHTML = `<div class="jd-alat">
        ${J.ubah ? '<button type="button" class="btn-mini primer" id="btnImpor">Impor dari SIPORTO</button>' : ""}
        <div class="jd-chip" role="group" aria-label="Saring program">${["", ...A.PROGRAM].filter((p) => !p || jumlah(p)).map((p) => `<button type="button" data-program="${p}" class="${saring.program === p ? "aktif" : ""}" aria-pressed="${saring.program === p}">${p ? J.PROGRAM[p] : "Semua"} <span>${jumlah(p)}</span></button>`).join("")}</div>
        <input type="search" id="cariMk" placeholder="Cari mata kuliah atau kode dosen" value="${esc(saring.cari)}" aria-label="Cari mata kuliah atau kode dosen">
        ${tanpa ? `<label class="cek"><input type="checkbox" id="tanpaDosen" ${saring.tanpaDosen ? "checked" : ""}> Hanya yang belum ada dosen (${tanpa})</label>` : ""}
        <button type="button" class="btn-mini kanan" id="btnRuang">Ruang SGLC & luar departemen</button>
      </div>
      <div class="jd-pita" id="mkTerpilih" hidden><span></span><button type="button" class="btn-mini" id="mkKuota">Ubah kuota</button><button type="button" class="btn-mini bahaya" id="mkHapus">Keluarkan dari jadwal</button><button type="button" class="btn-mini" id="mkBatal">Batal pilih</button></div>
      <div class="jd-bungkus"><table class="jd-tabel" id="tabelMk"><thead><tr>${J.ubah ? '<th class="c" aria-label="Pilih"></th>' : ""}<th>Mata kuliah</th><th>Sifat</th><th>Kelas</th><th>Kuota</th><th title="Jumlah slot 50 menit tiap pertemuan dalam seminggu">Pertemuan</th><th>Dosen pengampu</th><th></th></tr></thead></table></div>
      <p class="jd-catatan">Kelas yang pengaturannya sama ditulis dalam satu baris (A, B). Mengubah kuota, pertemuan, atau dosen di baris itu berlaku untuk semua kelasnya; untuk membedakan A dan B, buka Atur. Pertemuan dihitung dalam slot 50 menit: 3 SKS biasanya 2 + 1 di hari berbeda, 1 SKS praktikum 3 slot.</p>`;
    isiTabel();
    $(".jd-alat", root).addEventListener("click", (e) => {
      const p = e.target.closest("[data-program]");
      if (p) { saring.program = p.dataset.program; $$(".jd-chip button", root).forEach((b) => { const on = b === p; b.classList.toggle("aktif", on); b.setAttribute("aria-pressed", on); }); isiTabel(); }
      else if (e.target.closest("#btnImpor")) bukaImpor();
      else if (e.target.closest("#btnRuang")) J.halaman.ruangLuar();
    });
    $("#cariMk").addEventListener("input", (e) => { saring.cari = e.target.value.trim().toLowerCase(); isiTabel(); });
    if (tanpa) $("#tanpaDosen").addEventListener("change", (e) => { saring.tanpaDosen = e.target.checked; isiTabel(); });
    $("#mkBatal").addEventListener("click", () => { saring.pilih.clear(); isiTabel(); });
    $("#mkHapus").addEventListener("click", async () => {
      const ms = [...saring.pilih].map((id) => J.K.mk.get(id));
      if (await J.tanya(`Keluarkan ${ms.length} mata kuliah?`, `${esc(ms.slice(0, 6).map((m) => m.nama).join(", "))}${ms.length > 6 ? `, dan ${ms.length - 6} lainnya` : ""} dikeluarkan dari jadwal semester ini beserta letaknya di semua simulasi. Data di SIPORTO tidak berubah.`, "Keluarkan", true)
          && await J.panggil("jd_hapus_mk", { p_ids: ms.map((m) => m.id) }, `${ms.length} mata kuliah dikeluarkan.`)) { saring.pilih.clear(); await J.muat(); }
    });
    $("#mkKuota").addEventListener("click", async () => {
      const r = await J.swal({ title: "Ubah kuota", input: "number", inputLabel: `Kuota tiap kelas untuk ${saring.pilih.size} mata kuliah`, inputAttributes: { min: 1, max: 1000 }, showCancelButton: true, confirmButtonText: "Ubah kuota", inputValidator: (v) => (Number(v) >= 1 && Number(v) <= 1000 ? undefined : "Isi 1 sampai 1000.") });
      if (!r.isConfirmed) return;
      const ids = J.D.kelas.filter((k) => saring.pilih.has(k.mk)).map((k) => k.id);
      if (await J.panggil("jd_atur_kelas", { p_ids: ids, p: { kuota: Number(r.value) } }, `Kuota ${ids.length} kelas diubah.`)) { saring.pilih.clear(); await J.muat(); }
    });
    const t = $("#tabelMk");
    t.addEventListener("click", (e) => { const b = e.target.closest("[data-atur]"); if (b) bukaEditor(b.dataset.atur); });
    t.addEventListener("change", (e) => {
      const el = e.target;
      if (el.dataset.pilih) { if (el.checked) saring.pilih.add(el.dataset.pilih); else saring.pilih.delete(el.dataset.pilih); $$(`tr[data-mk="${el.dataset.pilih}"]`, t).forEach((r) => r.classList.toggle("terpilih", el.checked)); ringkasPilih(); return; }
      if (!el.dataset.ids) return;
      const ids = el.dataset.ids.split(",");
      if (el.classList.contains("dosen")) {
        const { ids: ds, salah } = bacaDosen(el.value);
        if (salah.length) { el.classList.add("salah"); J.toast(`Kode dosen ${salah.join(", ")} tidak ada di Pengguna & Akses.`, "bad"); return; }
        ubahKelas(el, ids, { dosen: ds });
      } else if (el.classList.contains("kuota")) {
        const n = Number(el.value); if (!(n >= 1 && n <= 1000)) { el.classList.add("salah"); J.toast("Kuota 1 sampai 1000.", "bad"); return; }
        el.classList.remove("salah"); ubahKelas(el, ids, { kuota: n });
      } else if (el.classList.contains("pola")) ubahKelas(el, ids, { pola: el.value.split(",").map(Number) });
    });
  };
  /** Ubah cepat dari tabel: perbarui data di layar dulu, kembalikan bila server menolak. */
  async function ubahKelas(el, ids, p) {
    const lama = ids.map((id) => ({ ...J.K.kelas.get(id) })), sama = ids.every((id) => { const k = J.D.kelas.find((x) => x.id === id); return Object.keys(p).every((f) => JSON.stringify(k[f]) === JSON.stringify(p[f])); });
    if (sama) { if (p.dosen) el.value = J.kodeDosen(p.dosen); return; }
    J.D.kelas.forEach((k) => { if (ids.includes(k.id)) Object.assign(k, p); });
    segarkanKonteks();
    if (p.dosen) el.value = J.kodeDosen(p.dosen);
    if (await J.panggil("jd_atur_kelas", { p_ids: ids, p })) {
      el.classList.add("tersimpan"); setTimeout(() => el.classList.remove("tersimpan"), 900);
      if (p.pola) await J.muat();                                            // letak di papan bisa ikut berubah
      return;
    }
    J.D.kelas.forEach((k) => { const l = lama.find((x) => x.id === k.id); if (l) Object.keys(p).forEach((f) => { k[f] = l[f]; }); });
    segarkanKonteks(); isiTabel();
  }
  function segarkanKonteks() { J.K = A.siapkan(J.D); J.unit = A.unitUjian(J.K); J.hitungUlang(); J.segarkanLangkah(); }

  /* ================================================================== dialog Atur MK */
  function bukaEditor(id) {
    const m = J.K.mk.get(id), mati = J.ubah ? "" : "disabled";
    const st = { teori: m.sks_teori, praktikum: m.sks_praktikum, kelas: J.D.kelas.filter((k) => k.mk === id).map((k) => ({ ...k, dosenTeks: J.kodeDosen(k.dosen) })).sort((a, b) => (a.label < b.label ? -1 : 1)) };
    const wadah = J.modal(m.nama, `<form id="fMk" class="jd-form" novalidate>
      <p class="jd-sub">${esc(m.kode)}, Kurikulum ${esc(m.kurikulum.split("-").pop())}, ${m.sks} SKS di SIPORTO, ${esc(J.PROGRAM[m.program])}${m.bracket ? `. Jadwal pasti FT: ${esc(A.teksBracket(m.bracket))}` : ""}</p>
      <div class="jd-baris-form lima">
        <div class="form-group"><label for="eKe">Diambil semester</label><input type="number" id="eKe" min="1" max="14" value="${m.ke || ""}" ${mati}></div>
        <div class="form-group"><label for="eSifat">Sifat</label><select id="eSifat" ${mati}>${Object.entries(J.SIFAT).map(([k, v]) => `<option value="${k}"${m.sifat === k ? " selected" : ""}>${v}</option>`).join("")}</select></div>
        <div class="form-group"><label for="eTeori">SKS teori</label><input type="number" id="eTeori" min="0" max="12" value="${m.sks_teori}" ${mati}></div>
        <div class="form-group"><label for="ePrak">SKS praktikum</label><input type="number" id="ePrak" min="0" max="6" value="${m.sks_praktikum}" ${mati}></div>
        <label class="cek"><input type="checkbox" id="eUjian" ${m.ujian ? "checked" : ""} ${mati}> Ada UTS dan UAS</label>
      </div>
      <p class="jd-hitung warn" id="eSelisih" hidden></p>
      <div id="eKelas"></div>
      <div class="form-group"><label for="eCat">Catatan</label><input type="text" id="eCat" maxlength="500" value="${esc(m.catatan || "")}" placeholder="Mis. jadwal mengikuti MIPA" ${mati}></div>
      ${J.ubah ? '<div class="jd-kaki-form"><button type="button" class="btn-mini" data-tutup>Batal</button><button type="submit" class="btn-mini primer besar">Simpan</button></div>' : ""}</form>`);
    const f = $("#fMk", wadah), eKelas = $("#eKelas", f);
    const baca = () => $$("tr[data-i]", eKelas).forEach((tr) => {
      const k = st.kelas[Number(tr.dataset.i)], v = (n) => $(`[name=${n}]`, tr).value;
      Object.assign(k, { label: v("label").trim().toUpperCase(), kuota: v("kuota"), pola: v("pola").split(",").map(Number), dosenTeks: v("dosen"), luar: v("luar").trim() || null, peserta: v("peserta").split(/[,\s]+/).map((x) => x.trim().toUpperCase()).filter(Boolean) });
      if (!k.peserta.length) k.peserta = null;
    });
    const gambar = () => {
      eKelas.innerHTML = ["teori", "praktikum"].filter((j) => st[j] > 0).map((j) => {
        const xs = st.kelas.map((k, i) => [k, i]).filter(([k]) => k.jenis === j);
        return `<fieldset class="jd-kelas"><legend>${j === "teori" ? "Kelas teori" : "Kelas praktikum"}</legend>
          <div class="jd-bungkus"><table class="jd-tabel padat"><thead><tr><th>Kelas</th><th>Kuota</th><th>Pertemuan</th><th>Dosen pengampu</th><th>Dosen luar</th><th title="Kosongkan agar otomatis. Isi bila kelas ini diikuti kelas mahasiswa tertentu, mis. 3C diikuti A dan B.">Mahasiswa kelas</th><th></th></tr></thead><tbody>
          ${xs.map(([k, i]) => `<tr data-i="${i}"><td><input name="label" value="${esc(k.label)}" maxlength="5" size="4" aria-label="Nama kelas" ${mati}></td><td><input name="kuota" type="number" min="1" max="1000" value="${k.kuota}" aria-label="Kuota" ${mati}></td>
            <td>${htmlPola(j, st[j], k.pola, `name="pola" aria-label="Pertemuan" ${mati}`)}</td><td><input name="dosen" class="dosen" value="${esc(k.dosenTeks)}" placeholder="CLV/HST" autocomplete="off" aria-label="Dosen" ${mati}></td>
            <td><input name="luar" value="${esc(k.luar || "")}" maxlength="80" placeholder="Mis. MIPA" aria-label="Dosen luar" ${mati}></td><td><input name="peserta" value="${esc((k.peserta || []).join(", "))}" placeholder="Otomatis" aria-label="Mahasiswa kelas" ${mati}></td>
            <td>${J.ubah && xs.length > 1 ? `<button type="button" class="btn-hapus" data-hapus="${i}" aria-label="Hapus kelas ${esc(k.label)}">&times;</button>` : ""}</td></tr>`).join("")}</tbody></table></div>
          ${J.ubah ? `<div class="jd-aksi-kelas"><button type="button" class="btn-mini" data-tambah="${j}">Tambah kelas</button>${xs.length > 1 ? `<button type="button" class="btn-mini" data-samakan="${j}">Samakan dosen dengan kelas ${esc(xs[0][0].label)}</button>` : ""}</div>` : ""}</fieldset>`;
      }).join("") || '<p class="jd-hitung warn">Isi SKS teori atau praktikum.</p>';
      const n = st.teori + st.praktikum, s = $("#eSelisih", f); s.hidden = n === m.sks; s.textContent = `Jumlah SKS teori dan praktikum ${n}, sedangkan di SIPORTO ${m.sks}. Bila SIPORTO yang keliru, perbaiki juga di sana.`;
    };
    const kelasBaru = (jenis) => {
      const sama = st.kelas.filter((k) => k.jenis === jenis), pakai = new Set(sama.map((k) => k.label)), contoh = sama[0] || st.kelas[0];
      let label = m.program === "IUP" && !pakai.has("IUP") ? "IUP" : [..."ABCDEFGHIJKLMNOPQRSTUVWXYZ"].find((x) => !pakai.has(x));
      if (!label) label = `X${sama.length}`;
      return { jenis, label, kuota: contoh ? contoh.kuota : 70, pola: opsiPola(jenis, st[jenis])[0] || [2], dosenTeks: contoh ? contoh.dosenTeks : "", luar: contoh ? contoh.luar : null, peserta: null };
    };
    gambar();
    if (!J.ubah) return;
    eKelas.addEventListener("click", (e) => {
      const h = e.target.closest("[data-hapus]"), t = e.target.closest("[data-tambah]"), s = e.target.closest("[data-samakan]");
      if (!h && !t && !s) return;
      baca();
      if (h) st.kelas.splice(Number(h.dataset.hapus), 1);
      if (t) st.kelas.push(kelasBaru(t.dataset.tambah));
      if (s) { const xs = st.kelas.filter((k) => k.jenis === s.dataset.samakan); xs.forEach((k) => { k.dosenTeks = xs[0].dosenTeks; k.luar = xs[0].luar; }); }
      gambar();
    });
    ["eTeori", "ePrak"].forEach((x) => $(`#${x}`, f).addEventListener("change", () => {
      baca();
      const jenis = x === "eTeori" ? "teori" : "praktikum", lama = st[jenis], baru = Math.max(0, Number($(`#${x}`, f).value) || 0), ada = st.kelas.filter((k) => k.jenis === jenis);
      st[jenis] = baru;
      if (!baru) st.kelas = st.kelas.filter((k) => k.jenis !== jenis);
      else if (!ada.length) st.kelas.filter((k) => k.jenis !== jenis).map((k) => ({ ...k, id: undefined, jenis, pola: opsiPola(jenis, baru)[0] || [baru] })).forEach((k) => st.kelas.push(k));
      else if (lama !== baru) ada.forEach((k) => { k.pola = opsiPola(jenis, baru)[0] || [baru]; });
      if (baru && !st.kelas.some((k) => k.jenis === jenis)) st.kelas.push(kelasBaru(jenis));
      gambar();
    }));
    f.addEventListener("submit", async (e) => {
      e.preventDefault(); baca();
      for (const k of st.kelas) {
        const { ids, salah } = bacaDosen(k.dosenTeks);
        if (salah.length) { J.toast(`Kelas ${k.label}: kode dosen ${salah.join(", ")} tidak ada di Pengguna & Akses.`, "bad"); return; }
        k.dosen = ids;
      }
      const hilang = J.D.kelas.filter((k) => k.mk === id && !st.kelas.some((x) => x.id === k.id)), terpakai = hilang.filter((k) => J.D.simulasi.some((s) => [...s.pos.keys()].some((x) => x.startsWith(k.id))));
      if (terpakai.length && !await J.tanya("Hapus kelas yang sudah dijadwalkan?", `Kelas ${esc(terpakai.map((k) => k.label).join(", "))} sudah diletakkan di papan. Letaknya ikut terhapus.`, "Hapus kelas", true)) return;
      const p = { ke: $("#eKe", f).value, sifat: $("#eSifat", f).value, teori: st.teori, praktikum: st.praktikum, ujian: $("#eUjian", f).checked, catatan: $("#eCat", f).value,
        kelas: st.kelas.map((k) => ({ id: k.id || null, jenis: k.jenis, label: k.label, kuota: Number(k.kuota), pola: k.pola, peserta: k.peserta || [], luar: k.luar || "", dosen: k.dosen })) };
      if (await J.panggil("jd_simpan_mk", { p_id: id, p }, `${m.nama} disimpan.`)) { J.tutupModal(); await J.muat(); }
    });
  }
  J.halaman.editorMk = bukaEditor;
  /** Keadaan penuh satu MK untuk jd_simpan_mk (dipakai tombol "Tidak diujikan" di papan ujian). */
  J.mkPenuh = (id) => {
    const m = J.K.mk.get(id);
    return { ke: m.ke || "", sifat: m.sifat, teori: m.sks_teori, praktikum: m.sks_praktikum, ujian: m.ujian, catatan: m.catatan || "",
      kelas: J.D.kelas.filter((k) => k.mk === id).map((k) => ({ id: k.id, jenis: k.jenis, label: k.label, kuota: k.kuota, pola: k.pola, peserta: k.peserta || [], luar: k.luar || "", dosen: k.dosen })) };
  };

  /* ================================================================== dialog impor SIPORTO */
  const SUMBER = { bm: ["Beban Mengajar", "ok"], siporto: ["Penawaran SIPORTO", ""], bawaan: ["Bawaan", "dim"] };
  async function bukaImpor() {
    const wadah = J.modal(`Impor mata kuliah ${J.D.semester.label}`, '<div class="jd-muat"><div class="loader"></div><p>Membaca katalog SIPORTO…</p></div>');
    let kat;
    try { kat = await U.rpc("jd_katalog", { p_semester: J.D.semester.kode }); } catch (e) { wadah.innerHTML = `<p class="jd-hitung warn">${esc(J.galat(e))}</p>`; return; }
    if (!document.contains(wadah) || !$("#modalUtama").classList.contains("buka")) return;
    const genap = J.D.semester.kode.endsWith("-2"), adaBm = Object.keys(kat.bm).length > 0;
    const st = { program: "S1", pakaiBm: adaBm, cari: "", semester: "sesuai", tahun: null, rows: {}, pilih: new Set(), bawaan: JSON.parse(JSON.stringify(J.D.semester.bawaan)) };
    const susun = () => {
      const sem = { kode: J.D.semester.kode, bawaan: st.bawaan, aturan: J.D.semester.aturan };
      A.PROGRAM.forEach((p) => { st.rows[p] = A.rencanaImpor(kat, sem, p, { pakaiBm: st.pakaiBm }); });
      st.pilih = new Set(A.PROGRAM.flatMap((p) => st.rows[p].filter((r) => r.pilih).map((r) => `${p}|${r.mk_id}`)));
    };
    susun();
    const B = [["S1W", "S1 wajib"], ["S1P", "S1 pilihan"], ["IUP", "IUP"], ["S2", "S2"], ["MBR", "S2 MBR"], ["S3", "S3"]];
    wadah.innerHTML = `<div class="jd-impor-atas">
        ${adaBm ? `<label class="cek"><input type="checkbox" id="iBm" checked> Ambil pembagian kelas dan dosen dari Pembagian Beban Mengajar ${esc(J.D.semester.label)}</label>` : `<p class="jd-hitung">Pembagian Beban Mengajar ${esc(J.D.semester.label)} belum ada. Pilihan awal: ${Object.values(st.rows).flat().some((r) => r.sumber === "siporto") ? "mata kuliah yang ditawarkan di SIPORTO" : `mata kuliah wajib semester ${genap ? "genap" : "ganjil"} kurikulum terbaru`}. Untuk IUP dan S2 MBR, centang sendiri yang dibuka.</p>`}
        <details class="jd-bawaan"><summary>Bawaan jumlah kelas dan kuota</summary><div>${B.map(([k, n]) => `<fieldset><legend>${n}</legend><label><input type="number" min="1" max="10" data-b="${k}" data-j="0" value="${st.bawaan[k][0]}" aria-label="Jumlah kelas ${n}"> kelas</label><label><input type="number" min="1" max="1000" data-b="${k}" data-j="1" value="${st.bawaan[k][1]}" aria-label="Kuota ${n}"> kursi</label></fieldset>`).join("")}</div></details></div>
      <div class="jd-alat"><div class="jd-chip" role="group" aria-label="Program" id="iProgram"></div>
        <select id="iSem" aria-label="Semester kurikulum"><option value="sesuai">Semester ${genap ? "genap" : "ganjil"}</option><option value="">Semua semester</option><option value="pilih">Hanya yang dicentang</option></select>
        <select id="iTahun" aria-label="Kurikulum"></select>
        <input type="search" id="iCari" placeholder="Cari mata kuliah atau kode" aria-label="Cari mata kuliah"></div>
      <div class="jd-bungkus jd-impor"><table class="jd-tabel padat"><thead><tr><th class="c"><input type="checkbox" id="iSemua" aria-label="Centang semua yang tampil"></th><th>Mata kuliah</th><th>SKS</th><th>Semester</th><th>Sifat</th><th>Kelas dan kuota</th><th>Dosen</th><th>Sumber</th></tr></thead><tbody id="iIsi"></tbody></table></div>
      <div class="jd-kaki-form"><span id="iRingkas" class="muted"></span><button type="button" class="btn-mini" data-tutup>Batal</button><button type="button" class="btn-mini primer besar" id="iKirim"></button></div>`;
    const tampil = () => st.rows[st.program].filter((r) => {
      const c = st.pilih.has(`${st.program}|${r.mk_id}`);
      if (st.cari) return `${r.nama} ${r.kode}`.toLowerCase().includes(st.cari);
      if (st.semester === "pilih") return c;
      if (st.tahun && String(r.tahun) !== st.tahun) return c;
      return st.semester === "sesuai" ? c || r.sesuai === true || (r.sesuai === null && !r.tanpaKelas) : true;
    });
    const teksKelas = (r) => { const t = new Map(); r.kelas.forEach((k) => { const x = `${k.jenis === "praktikum" && r.teori ? "praktikum " : ""}${k.kuota}`; if (!t.has(x)) t.set(x, []); t.get(x).push(k.label); }); return [...t].map(([x, l]) => `<b>${esc(l.join(", "))}</b> ${esc(x)}`).join("; "); };
    const gambar = () => {
      $("#iProgram").innerHTML = A.PROGRAM.map((p) => { const n = [...st.pilih].filter((x) => x.startsWith(`${p}|`)).length; return `<button type="button" data-p="${p}" class="${st.program === p ? "aktif" : ""}" aria-pressed="${st.program === p}">${J.PROGRAM[p]} <span>${n}</span></button>`; }).join("");
      const tahun = [...new Set(st.rows[st.program].map((r) => r.tahun))].sort((a, b) => b - a);
      if (st.tahun === null) st.tahun = String(tahun[0] || "");                       // mulai dari kurikulum terbaru program itu (S1: 2026)
      $("#iTahun").innerHTML = `<option value="">Semua kurikulum</option>${tahun.map((t) => `<option value="${t}"${String(t) === st.tahun ? " selected" : ""}>Kurikulum ${t}</option>`).join("")}`;
      const xs = tampil();
      $("#iIsi").innerHTML = xs.map((r) => {
        const id = `${st.program}|${r.mk_id}`, mati = r.ada || !r.sks, ds = [...new Set(r.kelas.flatMap((k) => k.dosen))], [s, w] = SUMBER[r.sumber], luar = r.kelas.find((k) => k.luar);
        return `<tr class="${mati ? "mati" : ""}"><td class="c"><input type="checkbox" data-id="${id}" ${st.pilih.has(id) ? "checked" : ""} ${mati ? "disabled" : ""} aria-label="Impor ${esc(r.nama)}"></td>
          <td class="nama"><strong>${esc(r.nama)}</strong><small>${esc(r.kode)}, Kurikulum ${r.tahun}${r.ada ? ". Sudah ada di jadwal" : !r.sks ? ". SKS belum diisi di SIPORTO" : r.tanpaKelas ? ". Biasanya tanpa kelas terjadwal" : ""}</small>${r.bracket ? `<small class="ft">Jadwal pasti FT: ${esc(A.teksBracket(r.bracket))}</small>` : ""}</td>
          <td>${r.praktikum && r.teori ? `${r.teori} + ${r.praktikum} praktikum` : r.sks ?? "–"}${r.sksBm ? `<small class="cat">Beban Mengajar: ${r.sksBm}</small>` : ""}</td><td>${r.ke || "–"}</td><td>${J.SIFAT[r.sifat]}</td><td>${teksKelas(r)}</td>
          <td>${esc(J.kodeDosen(ds))}${luar ? `${ds.length ? " + " : ""}<span class="luar">${esc(luar.luar)}</span>` : ""}</td><td><span class="badge ${w}">${s}</span></td></tr>`;
      }).join("") || '<tr><td colspan="8" class="kosong">Tidak ada mata kuliah pada saringan ini.</td></tr>';
      const aktif = xs.filter((r) => !r.ada && r.sks), c = aktif.filter((r) => st.pilih.has(`${st.program}|${r.mk_id}`)).length, semua = $("#iSemua");
      semua.checked = aktif.length > 0 && c === aktif.length; semua.indeterminate = c > 0 && c < aktif.length;
      const n = st.pilih.size, k = A.PROGRAM.reduce((a, p) => a + st.rows[p].filter((r) => st.pilih.has(`${p}|${r.mk_id}`)).reduce((b, r) => b + r.kelas.length, 0), 0);
      $("#iKirim").textContent = n ? `Impor ${n} mata kuliah` : "Pilih mata kuliah dulu"; $("#iKirim").disabled = !n; $("#iRingkas").textContent = n ? `${k} kelas akan dibuat.` : "";
    };
    gambar();
    wadah.addEventListener("click", async (e) => {
      const p = e.target.closest("[data-p]");
      if (p) { st.program = p.dataset.p; st.tahun = null; gambar(); return; }
      if (e.target.id !== "iKirim") return;
      const rows = A.PROGRAM.flatMap((x) => st.rows[x].filter((r) => st.pilih.has(`${x}|${r.mk_id}`))).map((r) => ({ program: r.program, mk_id: r.mk_id, ke: r.ke || "", sifat: r.sifat, teori: r.teori, praktikum: r.praktikum, kelas: r.kelas.map((k) => ({ jenis: k.jenis, label: k.label, kuota: k.kuota, dosen: k.dosen, luar: k.luar || "", ...(k.pola ? { pola: k.pola } : {}) })) }));
      if (JSON.stringify(st.bawaan) !== JSON.stringify(J.D.semester.bawaan)) {
        const c = J.D.semester;
        if (!await J.panggil("jd_simpan_semester", { p_kode: c.kode, p: { ...Object.fromEntries(MASA.flatMap(([m]) => [`${m}_mulai`, `${m}_selesai`]).map((x) => [x, c[x]])), libur: c.libur, bawaan: st.bawaan } })) return;
      }
      const h = await J.panggil("jd_impor", { p_semester: J.D.semester.kode, p_rows: rows });
      if (h) { J.toast(`${h.mk} mata kuliah (${h.kelas} kelas) diimpor.`, "ok"); J.tutupModal(); await J.muat(); }
    });
    wadah.addEventListener("change", (e) => {
      const el = e.target;
      if (el.dataset.id) { if (el.checked) st.pilih.add(el.dataset.id); else st.pilih.delete(el.dataset.id); gambar(); }
      else if (el.id === "iSemua") { tampil().filter((r) => !r.ada && r.sks).forEach((r) => { const id = `${st.program}|${r.mk_id}`; if (el.checked) st.pilih.add(id); else st.pilih.delete(id); }); gambar(); }
      else if (el.id === "iBm") { st.pakaiBm = el.checked; susun(); gambar(); }
      else if (el.id === "iSem") { st.semester = el.value; gambar(); }
      else if (el.id === "iTahun") { st.tahun = el.value; gambar(); }
      else if (el.dataset.b) { const n = Number(el.value), maks = el.dataset.j === "0" ? 10 : 1000; if (!(n >= 1 && n <= maks)) { el.value = st.bawaan[el.dataset.b][el.dataset.j]; return; } st.bawaan[el.dataset.b][el.dataset.j] = n; const c = new Set(st.pilih); susun(); st.pilih = c; gambar(); }
    });
    $("#iCari").addEventListener("input", (e) => { st.cari = e.target.value.trim().toLowerCase(); gambar(); });
  }
  J.halaman.impor = bukaImpor;

  /* ================================================================== dialog ruang luar departemen */
  const htmlJatah = (jatah, nama) => `<table class="jd-jatah" aria-label="Jatah waktu"><thead><tr><th></th>${[1, 2, 3, 4].map((s) => `<th>Sesi ${s}</th>`).join("")}</tr></thead><tbody>${[1, 2, 3, 4, 5, ...(J.D.semester.sabtu ? [6] : [])].map((h) => `<tr><th>${A.HARI[h]}</th>${[1, 2, 3, 4].map((s) => `<td><input type="checkbox" name="${nama}" value="${h * 10 + s}" ${jatah.includes(h * 10 + s) ? "checked" : ""} aria-label="${A.HARI[h]} sesi ${s}"></td>`).join("")}</tr>`).join("")}</tbody></table>`;
  const teksJatah = (r) => { if (!r.jatah.length) return "Semua waktu"; const h = new Map(); r.jatah.forEach((x) => { const d = Math.floor(x / 10); if (!h.has(d)) h.set(d, []); h.get(d).push(x % 10); }); return [...h].map(([d, s]) => `${A.HARI[d]} sesi ${s.join(", ")}`).join("; "); };
  J.halaman.ruangLuar = (sunting) => {
    const xs = J.D.ruang_luar, r = xs.find((x) => x.id === sunting);
    const pakai = (id) => J.D.simulasi.reduce((n, s) => n + [...s.pos.values()].filter((p) => p.r === `L:${id}`).length + [...s.uji.values()].filter((u) => u.r.includes(`L:${id}`)).length, 0);
    const w = J.modal("Ruang SGLC dan luar departemen", `<p class="jd-sub">Kuliah bersama tahun pertama memakai ruang SGLC yang diatur fakultas. Daftarkan ruangnya di sini supaya ikut diperiksa (bentrok dan kapasitas). Ruang ini tidak diterbitkan ke Pesan Ruang. Selama ruangnya belum diumumkan, pakai "SGLC (ruang menyusul)".</p>
      <div class="jd-bungkus"><table class="jd-tabel padat"><thead><tr><th>Ruang</th><th>Kapasitas</th><th>Waktu yang dijatah</th><th>Catatan</th>${J.ubah ? "<th></th>" : ""}</tr></thead><tbody>${xs.map((x) => `<tr class="${sunting === x.id ? "terpilih" : ""}"><td><strong>${esc(x.nama)}</strong><small>${esc(x.gedung)}</small></td><td>${x.kapasitas ?? (x.bebas ? "–" : "Belum diisi")}</td><td>${x.bebas ? "Boleh dipakai beberapa kelas bersamaan" : esc(teksJatah(x))}</td><td>${esc(x.catatan || "")}</td>
        ${J.ubah ? `<td class="aksi"><button type="button" class="btn-mini" data-sunting="${x.id}">Ubah</button><button type="button" class="btn-hapus" data-buang="${x.id}" aria-label="Hapus ${esc(x.nama)}">&times;</button></td>` : ""}</tr>`).join("")}</tbody></table></div>
      ${J.ubah ? `<form id="fRuang" class="jd-form kotak" novalidate><h3>${r ? `Ubah ${esc(r.nama)}` : "Tambah ruang"}</h3>
        <div class="jd-baris-form"><div class="form-group lebar2"><label for="rNama">${r ? "Nama ruang" : "Nama ruang (beberapa sekaligus, pisahkan dengan koma)"}</label><input id="rNama" value="${esc(r ? r.nama : "")}" placeholder="${r ? "" : "4B2, 11B1, 5B3"}" maxlength="600" ${r ? "" : "autofocus"}></div>
        <div class="form-group"><label for="rGedung">Gedung</label><input id="rGedung" value="${esc(r ? r.gedung : "SGLC")}" maxlength="40"></div>
        <div class="form-group"><label for="rKap">Kapasitas</label><input id="rKap" type="number" min="1" max="5000" value="${r && r.kapasitas ? r.kapasitas : ""}" placeholder="Boleh kosong"></div></div>
        <details ${r && r.jatah.length ? "open" : ""}><summary>Batasi waktu yang dijatah fakultas</summary><p class="muted kecil">Centang sesi yang boleh dipakai. Kosongkan semua bila bebas.</p>${htmlJatah(r ? r.jatah : [], "jatah")}</details>
        <label class="cek"><input type="checkbox" id="rBebas" ${r && r.bebas ? "checked" : ""}> Boleh dipakai beberapa kelas bersamaan (ruang belum pasti, lapangan)</label>
        <div class="form-group"><label for="rCat">Catatan</label><input id="rCat" maxlength="300" value="${esc(r ? r.catatan || "" : "")}"></div>
        <div class="jd-kaki-form">${r ? '<button type="button" class="btn-mini" id="rBatal">Batal ubah</button>' : ""}<button type="submit" class="btn-mini primer besar">${r ? "Simpan ruang" : "Tambah ruang"}</button></div></form>` : ""}`);
    if (!J.ubah) return;
    w.onclick = async (e) => {
      const s = e.target.closest("[data-sunting]"), b = e.target.closest("[data-buang]");
      if (s) J.halaman.ruangLuar(s.dataset.sunting);
      else if (e.target.id === "rBatal") J.halaman.ruangLuar();
      else if (b) {
        const x = xs.find((y) => y.id === b.dataset.buang), n = pakai(x.id);
        if (n && !await J.tanya(`Hapus ruang ${esc(x.nama)}?`, `Ruang ini dipakai ${n} jadwal. Jamnya tetap, ruangnya menjadi kosong.`, "Hapus ruang", true)) return;
        if (await J.panggil("jd_hapus_ruang", { p_id: x.id }, `Ruang ${x.nama} dihapus.`)) { await J.muat(); J.halaman.ruangLuar(); }
      }
    };
    $("#fRuang", w).addEventListener("submit", async (e) => {
      e.preventDefault();
      const nama = $("#rNama", w).value.split(r ? /\u0000/ : /[,;\n]+/).map((x) => x.trim()).filter(Boolean);
      if (!nama.length) { J.toast("Isi nama ruangnya.", "bad"); return; }
      const p = { id: r ? r.id : null, gedung: $("#rGedung", w).value, kapasitas: $("#rKap", w).value, bebas: $("#rBebas", w).checked, catatan: $("#rCat", w).value, jatah: $$("[name=jatah]:checked", w).map((x) => Number(x.value)) };
      if (r) p.nama = nama[0]; else p.nama_banyak = nama;
      if (await J.panggil("jd_simpan_ruang", { p_semester: J.D.semester.kode, p }, r ? `Ruang ${nama[0]} disimpan.` : `${nama.length} ruang ditambahkan.`)) { await J.muat(); J.halaman.ruangLuar(); }
    });
  };
})();
