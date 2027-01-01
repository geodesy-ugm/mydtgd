/* ==========================================================================
   Simulasi Jadwal — aturan jadwal satu semester, dan tabel mata kuliah yang bisa diulang
   --------------------------------------------------------------------------
   J.halaman.aturan()     dialog "Aturan jadwal": urutan prioritas, jadwal pasti fakultas, jam yang dianjurkan kosong, ruang prioritas
   J.halaman.mengulang()  dialog "Cek mengulang": kelas mana yang bisa diambil mahasiswa semester lain pada satu simulasi
   Daftar aturannya ada di JadwalAturan.ATURAN (dan private.jd_aturan_bawaan di database); di sini hanya pengaturannya, disimpan per semester
   lewat RPC jd_simpan_aturan dan disalin ke semester berikutnya.
   ========================================================================== */
(function () {
  "use strict";
  const J = window.Jadwal, A = window.JadwalAturan, U = window.PR;
  const { esc } = U, { $, $$ } = J;
  const TINGKAT = [[3, "Wajib", "harus beres sebelum jadwal final"], [2, "Diutamakan", "ditandai kuning, tidak menghalangi final"], [1, "Imbauan", "ditandai biru, tidak menghalangi final"], [0, "Tidak diperiksa", ""]];
  const KELAS_TINGKAT = ["mati", "imbau", "lunak", "keras"];
  const TAB = [["urut", "Urutan prioritas"], ["istirahat", "Batas harian dan jeda"], ["ft", "Jadwal pasti fakultas"], ["sglc", "Kuliah di SGLC"], ["kosong", "Jam dianjurkan kosong"], ["ruang", "Pemakaian ruang"]];

  /* ================================================================== dialog aturan */
  J.halaman.aturan = (tab = "urut") => {
    const c = J.D.semester, a = A.lengkapiAturan(JSON.parse(JSON.stringify(c.aturan || {}))), mati = J.ubah ? "" : "disabled";
    const st = { bag: J.rute.tab === "ujian" ? "ujian" : "kuliah", tingkat: a.tingkat, bracket: a.bracket, iup: a.iup, kosong: a.kosong, ruang: a.ruang, ist: a.istirahat, briefing: a.briefing, sglc: a.sglc };
    const ruang = J.D.ruang.filter((r) => r.aktif && !r.bebas && r.kelompok === "kuliah" || (st.ruang[r.kode] || []).length);
    const w = J.modal(`Aturan jadwal ${c.label}`, `<p class="jd-sub">Berlaku untuk semua simulasi semester ini dan disalin ke semester berikutnya. Jam salat Jumat dan hari libur diatur di Kalender semester.</p>
      <form id="fAtur" class="jd-form" novalidate>
      <div class="jd-chip atr-tab" role="group" aria-label="Bagian aturan">${TAB.map(([id, nama]) => `<button type="button" data-tab="${id}">${nama}</button>`).join("")}</div>
      <section data-isi="urut">
        <div class="atr-kepala"><p>Yang di atas didahulukan. Ubah tingkatnya bila ada yang perlu diperketat atau dilonggarkan.</p><div class="jd-belah" role="group" aria-label="Jenis jadwal"><button type="button" data-bag="kuliah">Kuliah</button><button type="button" data-bag="ujian">Ujian</button></div></div>
        <div id="atrUrut"></div></section>
      <section data-isi="istirahat">
        <p>Supaya mahasiswa dan dosen sempat beristirahat. Yang dihitung kelasnya: mata kuliah 3 SKS yang dua pertemuannya disambung di hari yang sama terhitung satu kelas. Beda kelas atau beda semester tidak saling memengaruhi.</p>
        <div class="atr-batas">${[["maks", "Mahasiswa sekelas, mis. 6A, paling banyak", "kelas sehari", 1, 12], ["maks_dosen", "Dosen paling banyak", "kelas sehari", 1, 12], ["jeda", "Jeda di antara dua kelas paling sedikit", "menit", 0, 180]].map(([id, teks, satuan, min, maks]) => `<label><span>${teks}</span><input type="number" name="ist_${id}" min="${min}" max="${maks}" value="${st.ist[id]}" ${mati}><span>${satuan}</span></label>`).join("")}</div>
        <p>Istirahat siang 12.20–13.00 (40 menit) dihitung sebagai jeda. Isi 50 bila harus ada satu jam kuliah yang kosong, atau 0 bila tidak perlu jeda. Wajib atau sekadar imbauan diatur di Urutan prioritas.</p></section>
      <section data-isi="ft">
        <p>Mata kuliah bersama FT (MIPA dan sejenisnya). Kelasnya boleh pindah asal tetap di hari dan sesi ini. Nama mata kuliah harus sama dengan SIPORTO.</p>
        <div id="atrFt"></div>
        <div class="atr-kaki">${J.ubah ? '<button type="button" class="btn-mini" data-tambah="bracket">Tambah mata kuliah</button>' : ""}<label class="cek"><input type="checkbox" id="atrIup" ${st.iup ? "checked" : ""} ${mati}> Berlaku juga untuk IUP</label></div></section>
      <section data-isi="sglc">
        <p>Kuliah teori S1 yang diadakan di SGLC. Yang tidak tercantum di sini kuliahnya di ruang departemen. Ruang SGLC didaftarkan di langkah 1, tombol "Ruang SGLC & luar departemen".</p>
        <div class="atr-sem"><strong>Semua mata kuliah semester</strong><span class="atr-hari">${[1, 2, 3, 4, 5, 6, 7, 8].map((n) => `<label><input type="checkbox" name="sglcSem" value="${n}" ${st.sglc.semester.includes(n) ? "checked" : ""} ${mati}>${n}</label>`).join("")}</span></div>
        <strong>Ditambah mata kuliah ini, di semester berapa pun</strong><div id="atrSglc" class="atr-mks"></div>
        ${J.ubah ? '<div class="atr-kaki"><button type="button" class="btn-mini" data-tambah="sglc">Tambah mata kuliah</button></div>' : ""}</section>
      <section data-isi="kosong">
        <p>Dikosongkan satu semester supaya dosen dan mahasiswa punya waktu bersama. Tetap bisa dipakai bila perlu.</p>
        <div id="atrKosong"></div>${J.ubah ? '<div class="atr-kaki"><button type="button" class="btn-mini" data-tambah="kosong">Tambah jam</button></div>' : ""}</section>
      <section data-isi="ruang">
        <p>Centang program yang didahulukan di tiap ruang. Ruang tanpa centang dipakai bersama. Ruang briefing disisihkan untuk briefing praktikum sebelum ke lapangan, jadi sebisanya tidak dipakai kuliah.</p>
        <div class="jd-bungkus"><table class="jd-tabel padat atr-ruang"><thead><tr><th>Ruang</th><th>Kursi</th><th class="c">Briefing praktikum</th>${A.PROGRAM.map((p) => `<th class="c">${J.PROGRAM[p]}</th>`).join("")}</tr></thead><tbody>${ruang.map((r) => `<tr><td><strong>${esc(r.nama)}</strong></td><td>${r.kapasitas ?? "–"}</td><td class="c"><input type="checkbox" data-briefing value="${esc(r.kode)}" ${st.briefing.includes(r.kode) ? "checked" : ""} ${mati} aria-label="${esc(r.nama)} disisihkan untuk briefing praktikum"></td>${A.PROGRAM.map((p) => `<td class="c"><input type="checkbox" data-ruang="${esc(r.kode)}" value="${p}" ${(st.ruang[r.kode] || []).includes(p) ? "checked" : ""} ${mati} aria-label="${esc(r.nama)} diprioritaskan untuk ${J.PROGRAM[p]}"></td>`).join("")}</tr>`).join("")}</tbody></table></div></section>
      <datalist id="atrMk"></datalist>
      ${J.ubah ? '<div class="jd-kaki-form lekat"><span class="muted kecil">Tombol ini menyimpan semua bagian sekaligus.</span><button type="button" class="btn-mini" data-tutup>Batal</button><button type="submit" class="btn-mini primer besar">Simpan aturan</button></div>' : ""}</form>`);
    const f = $("#fAtur", w);
    let katalog = null;                                                        // nama MK S1 di SIPORTO → [{ke, tahun}], untuk saran dan pemeriksaan nama

    const ANGKA = { maksmhs: () => `${st.ist.maks} kelas`, maksdosen: () => `${st.ist.maks_dosen} kelas`, jedamhs: () => `${st.ist.jeda} menit`, jedadosen: () => `${st.ist.jeda} menit` };
    const gambarUrut = () => {
      const awalan = (x) => x.id.startsWith("u_") === (st.bag === "ujian"), tk = (x) => (x.tetap ? 3 : st.tingkat[x.id]);
      let n = 0;
      $("#atrUrut", f).innerHTML = TINGKAT.map(([t, nama, ket]) => {
        const xs = A.ATURAN.filter((x) => awalan(x) && tk(x) === t);
        return xs.length ? `<h4 class="${KELAS_TINGKAT[t]}">${nama}${ket ? ` <small>${ket}</small>` : ""}</h4><ol start="${n + 1}">${xs.map((x) => { n++; return `<li><span class="no">${n}</span><span>${esc(x.nama)}${ANGKA[x.id] ? ` (${ANGKA[x.id]()})` : ""}</span>${x.tetap ? '<span class="tetap">Selalu wajib</span>' : `<select data-tk="${x.id}" aria-label="Tingkat: ${esc(x.nama)}" ${mati}>${TINGKAT.map(([v, l]) => `<option value="${v}"${v === t ? " selected" : ""}>${l}</option>`).join("")}</select>`}</li>`; }).join("")}</ol>` : "";
      }).join("") + (J.ubah && A.ATURAN.some((x) => awalan(x) && !x.tetap && st.tingkat[x.id] !== x.tk) ? '<button type="button" class="tautan" data-bawaan>Kembalikan ke urutan bawaan</button>' : "");
      $$("[data-bag]", f).forEach((b) => { const on = b.dataset.bag === st.bag; b.classList.toggle("aktif", on); b.setAttribute("aria-pressed", on); });
    };
    /** Keadaan nama MK di SIPORTO: belum ada, atau tercatat di semester selain tahun pertama. */
    const statusMk = (nama) => {
      if (!katalog || !nama.trim()) return "";
      const xs = katalog.get(nama.trim().toLowerCase());
      if (!xs) return '<small class="cat">Belum ada di SIPORTO dengan nama ini</small>';
      const ke = xs[0].ke;
      return `<small class="${ke && ke > 2 ? "cat" : ""}">SIPORTO: Kurikulum ${xs[0].tahun}, semester ${ke || "belum diisi"}</small>`;
    };
    const statusSglc = (nama) => { const xs = katalog && nama.trim() && katalog.get(nama.trim().toLowerCase()); return !katalog || !nama.trim() ? "" : xs ? `<small>Semester ${xs[0].ke || "belum diisi"}</small>` : '<small class="cat">Belum ada di SIPORTO</small>'; };
    const hapus = (jenis, i, nama) => (J.ubah ? `<button type="button" class="btn-hapus" data-hapus="${jenis}" data-i="${i}" aria-label="Hapus ${esc(nama)}">&times;</button>` : "");
    const pilihan = (xs, kini) => xs.map(([v, l]) => `<option value="${v}"${v === kini ? " selected" : ""}>${l}</option>`).join("");
    const HARI = [1, 2, 3, 4, 5, ...(c.sabtu ? [6] : [])];
    const gambarFt = () => {
      $("#atrFt", f).innerHTML = st.bracket.length ? `<div class="jd-bungkus"><table class="jd-tabel padat atr-ft"><thead><tr><th>Mata kuliah</th><th>Hari</th><th>Sesi</th><th title="Kosongkan bila memakai jam departemen">Mulai</th><th></th></tr></thead><tbody>${st.bracket.map((b, i) => `<tr data-i="${i}">
        <td class="mk"><input type="text" name="mk" list="atrMk" value="${esc(b.mk)}" maxlength="150" aria-label="Nama mata kuliah" autocomplete="off" ${mati}><span data-status>${statusMk(b.mk)}</span></td>
        <td><span class="atr-hari">${HARI.map((h) => `<label><input type="checkbox" name="hari" value="${h}" ${b.hari.includes(h) ? "checked" : ""} ${mati}>${A.HARI[h].slice(0, 3)}</label>`).join("")}</span></td>
        <td><select name="sesi" aria-label="Sesi" ${mati}>${pilihan([1, 2, 3, 4].map((n) => [n, `Sesi ${n}`]), b.sesi)}</select></td>
        <td><input type="time" name="mulai" step="300" value="${b.mulai || ""}" aria-label="Jam mulai di fakultas" ${mati}><small data-jam>${jamFt(b)}</small></td><td>${hapus("bracket", i, b.mk || "baris ini")}</td></tr>`).join("")}</tbody></table></div>` : '<p class="muted">Belum ada mata kuliah dengan jadwal pasti.</p>';
    };
    const jamFt = (b) => { const s = J.K.slot[(b.sesi - 1) * 3]; return b.mulai ? `3 SKS: ${esc(/\(([^)]+)\)/.exec(A.teksBracket(b))[1])}` : `Jam departemen, ${s.mulai.replace(":", ".")}`; };
    const gambarSglc = () => { $("#atrSglc", f).innerHTML = st.sglc.mk.length ? st.sglc.mk.map((n, i) => `<div data-i="${i}"><input type="text" name="sglcMk" list="atrMk" value="${esc(n)}" maxlength="150" aria-label="Mata kuliah di SGLC" autocomplete="off" ${mati}><span data-status>${statusSglc(n)}</span>${hapus("sglc", i, n || "baris ini")}</div>`).join("") : '<p class="muted">Belum ada.</p>'; };
    const gambarKosong = () => {
      $("#atrKosong", f).innerHTML = st.kosong.length ? st.kosong.map((k, i) => `<div class="atr-jam" data-i="${i}"><select name="hari" aria-label="Hari" ${mati}>${pilihan(HARI.map((h) => [h, A.HARI[h]]), k.hari)}</select><input type="time" name="mulai" step="300" value="${k.mulai}" aria-label="Mulai" ${mati}><span>sampai</span><input type="time" name="selesai" step="300" value="${k.selesai}" aria-label="Selesai" ${mati}><input type="text" name="ket" value="${esc(k.ket || "")}" maxlength="150" placeholder="Untuk apa, mis. RKD dan kuliah umum" aria-label="Untuk apa" ${mati}>${hapus("kosong", i, `jam kosong ${A.HARI[k.hari]}`)}</div>`).join("") : '<p class="muted">Tidak ada jam yang dikosongkan.</p>';
    };
    const baca = () => {
      $$("#atrFt tr[data-i]", f).forEach((tr) => { const b = st.bracket[Number(tr.dataset.i)]; b.mk = $("[name=mk]", tr).value.trim(); b.hari = $$("[name=hari]:checked", tr).map((x) => Number(x.value)); b.sesi = Number($("[name=sesi]", tr).value); b.mulai = $("[name=mulai]", tr).value || null; });
      $$("#atrKosong [data-i]", f).forEach((d) => { if (!d.matches(".atr-jam")) return; const k = st.kosong[Number(d.dataset.i)]; k.hari = Number($("[name=hari]", d).value); ["mulai", "selesai", "ket"].forEach((n) => { k[n] = $(`[name=${n}]`, d).value.trim(); }); });
      st.iup = $("#atrIup", f).checked; ["maks", "maks_dosen", "jeda"].forEach((n) => { st.ist[n] = $(`[name=ist_${n}]`, f).value.trim(); });
      st.sglc = { semester: $$("[name=sglcSem]:checked", f).map((x) => Number(x.value)), mk: $$("[name=sglcMk]", f).map((x) => x.value.trim()) }; st.briefing = $$("[data-briefing]:checked", f).map((x) => x.value);
      st.ruang = {}; $$("[data-ruang]:checked", f).forEach((x) => { (st.ruang[x.dataset.ruang] = st.ruang[x.dataset.ruang] || []).push(x.value); });
    };
    const bukaTab = (id) => { $$("[data-tab]", f).forEach((b) => { const on = b.dataset.tab === id; b.classList.toggle("aktif", on); b.setAttribute("aria-pressed", on); }); $$("[data-isi]", f).forEach((x) => { x.hidden = x.dataset.isi !== id; }); };
    gambarUrut(); gambarFt(); gambarSglc(); gambarKosong(); bukaTab(tab);
    f.addEventListener("click", (e) => { const b = e.target.closest("[data-bag]"), t = e.target.closest("[data-tab]"); if (t) bukaTab(t.dataset.tab); else if (b) { st.bag = b.dataset.bag; gambarUrut(); } });
    if (!J.ubah) return;
    U.rpc("jd_katalog", { p_semester: c.kode }).then((k) => {
      if (!document.contains(f)) return;
      katalog = new Map();
      k.mk.filter((m) => m.jenjang === "S1").sort((x, y) => y.tahun - x.tahun).forEach((m) => { const n = m.nama.trim().toLowerCase(); if (!katalog.has(n)) katalog.set(n, []); katalog.get(n).push({ ke: m.ke, tahun: m.tahun, nama: m.nama }); });
      $("#atrMk", f).innerHTML = [...katalog.values()].map((x) => `<option value="${esc(x[0].nama)}"></option>`).join("");
      $$("#atrFt tr[data-i]", f).forEach((tr) => { $("[data-status]", tr).innerHTML = statusMk($("[name=mk]", tr).value); });
      $$("#atrSglc > div", f).forEach((d) => { $("[data-status]", d).innerHTML = statusSglc($("input", d).value); });
    }).catch(() => { /* hanya saran nama; dialog tetap bisa dipakai */ });
    f.addEventListener("click", (e) => {
      const t = e.target.closest("[data-tambah]"), h = e.target.closest("[data-hapus]");
      if (e.target.closest("[data-bawaan]")) { A.ATURAN.forEach((x) => { if (!x.tetap && x.id.startsWith("u_") === (st.bag === "ujian")) st.tingkat[x.id] = x.tk; }); gambarUrut(); return; }
      if (!t && !h) return;
      baca();
      if (h) (h.dataset.hapus === "sglc" ? st.sglc.mk : st[h.dataset.hapus]).splice(Number(h.dataset.i), 1);
      else if (t.dataset.tambah === "sglc") st.sglc.mk.push("");
      else if (t.dataset.tambah === "bracket") st.bracket.push({ mk: "", hari: [], sesi: 1, mulai: "07:00" });
      else st.kosong.push({ hari: 5, mulai: "09:00", selesai: "11:00", ket: "" });
      const jenis = t ? t.dataset.tambah : h.dataset.hapus; ({ bracket: gambarFt, sglc: gambarSglc, kosong: gambarKosong })[jenis]();
      if (t) $({ bracket: "#atrFt tr:last-child [name=mk]", sglc: "#atrSglc > div:last-child input", kosong: "#atrKosong .atr-jam:last-child select" }[jenis], f).focus();
    });
    f.addEventListener("change", (e) => {
      const tk = e.target.dataset.tk, tr = e.target.closest("#atrFt tr[data-i]");
      if (tk) { st.tingkat[tk] = Number(e.target.value); gambarUrut(); const s = $(`[data-tk="${tk}"]`, f); if (s) s.focus(); }
      if (e.target.name === "sglcMk") $("[data-status]", e.target.parentElement).innerHTML = statusSglc(e.target.value);
      if (e.target.name.startsWith("ist_")) { baca(); gambarUrut(); }
      if (tr && e.target.name === "sesi") $("[name=mulai]", tr).value = e.target.value === "1" ? "07:00" : "";     // jam fakultas yang sudah pasti baru sesi 1; sesi lain mulai dari jam departemen
      if (tr) { baca(); const b = st.bracket[Number(tr.dataset.i)]; $("[data-status]", tr).innerHTML = statusMk(b.mk); $("[data-jam]", tr).innerHTML = jamFt(b); }
    });
    f.addEventListener("submit", async (e) => {
      e.preventDefault(); baca();
      if (!(c.aturan || {}).sglc) { J.toast("Jalankan dahulu 20270101000400_pesanruang_jadwal_ruang.sql di SQL Editor Supabase, lalu muat ulang halaman.", "bad"); return; }
      const tingkat = Object.fromEntries(A.ATURAN.filter((x) => !x.tetap).map((x) => [x.id, st.tingkat[x.id]]));
      if (await J.panggil("jd_simpan_aturan", { p_kode: c.kode, p: { bracket: st.bracket, iup: st.iup, kosong: st.kosong, ruang: st.ruang, briefing: st.briefing, sglc: st.sglc, istirahat: st.ist, tingkat } }, "Aturan jadwal disimpan.")) { J.tutupModal(); await J.muat(); }
    });
  };

  /* ================================================================== MK yang bisa diulang / diambil semester lain */
  /** Per program: { program, kolom: ["4A", …], baris: [{ m, jenis, nama, pilihan, sel: { "4A": { bisa: [{label, belum}], tutup: [{label, blok, lawan}] } } }] } */
  J.tabelMengulang = (s) => {
    const xs = A.daftarJalur(J.K, s.pos);
    return A.PROGRAM.map((program) => {
      const js = xs.filter((j) => j.m.program === program), baris = new Map();
      js.forEach((j) => {
        const k = `${j.m.id}|${j.jenis}`;
        if (!baris.has(k)) baris.set(k, { m: j.m, jenis: j.jenis, nama: `${j.jenis === "praktikum" && !/^praktikum\b/i.test(j.m.nama) ? "Praktikum " : ""}${j.m.nama}`, pilihan: A.pilihan(j.m.sifat), sel: {} });
        baris.get(k).sel[j.kolom] = { bisa: j.hasil.filter((x) => x.bisa), tutup: j.hasil.filter((x) => !x.bisa) };
      });
      const kolom = [...new Map(js.map((j) => [j.kolom, j])).values()].sort((a, b) => a.ke - b.ke || (a.label < b.label ? -1 : 1)).map((j) => j.kolom);
      return { program, kolom, baris: [...baris.values()].sort((a, b) => a.pilihan - b.pilihan || a.m.ke - b.m.ke || (a.nama < b.nama ? -1 : 1)) };
    }).filter((t) => t.baris.length);
  };
  J.halaman.mengulang = (s, lihat) => {
    const ts = J.tabelMengulang(s), sebab = (x) => { const b = J.K.blok.get(x.lawan), p = s.pos.get(x.lawan); return `Kelas ${x.label} bersamaan dengan ${b.judul} (${A.HARI[p.h]} ${A.jamBlok(J.K, b, p)})`; };
    const tutup = ts.flatMap((t) => t.baris.flatMap((r) => t.kolom.filter((k) => r.sel[k] && !r.sel[k].bisa.length))).length, semua = ts.flatMap((t) => t.baris.flatMap((r) => Object.keys(r.sel))).length;
    const kotak = (x) => {
      if (!x) return '<td class="c tiada"></td>';
      if (!x.bisa.length) return `<td class="c tak"><button type="button" data-ke="${x.tutup[0].blok}" title="${esc(`${x.tutup.map(sebab).join(". ")}. Klik untuk melihatnya di papan.`)}">Tidak bisa</button></td>`;
      return `<td class="c" title="${esc(x.tutup.map(sebab).join(". "))}">${x.bisa.map((k) => (k.belum ? `<i>${esc(k.label)}</i>` : `<b>${esc(k.label)}</b>`)).join(", ")}</td>`;
    };
    const isi = (hanya) => ts.map((t) => {
      const grup = (nama, pil) => { const xs = t.baris.filter((r) => r.pilihan === pil && (!hanya || Object.values(r.sel).some((x) => !x.bisa.length))); return xs.length ? `<tr class="kohor"><th colspan="${t.kolom.length + 2}" scope="rowgroup">${nama}</th></tr>${xs.map((r) => `<tr><td class="nama"><strong>${esc(r.nama)}</strong></td><td class="c">${r.m.ke}</td>${t.kolom.map((k) => kotak(r.sel[k])).join("")}</tr>`).join("")}` : ""; };
      const badan = grup("Mata kuliah wajib, untuk yang mengulang", false) + grup("Mata kuliah pilihan", true);
      return badan ? `<h3>${J.PROGRAM[t.program]}</h3><div class="jd-bungkus"><table class="jd-tabel padat ulang"><thead><tr><th>Mata kuliah</th><th class="c">Semester</th>${t.kolom.map((k) => `<th class="c">${/^\d+$/.test(k) ? `Smt ${k}` : esc(k)}</th>`).join("")}</tr></thead><tbody>${badan}</tbody></table></div>` : "";
    }).join("") || `<p class="jd-hitung">${semua ? "Tidak ada yang tertutup." : "Semester ini hanya berisi satu angkatan, jadi tidak ada mata kuliah semester lain yang bisa diambil."}</p>`;
    const w = J.modal(`Mata kuliah yang bisa diulang, ${s.nama}`, `<p class="jd-sub">Kolom adalah kelompok mahasiswa, isinya kelas yang jamnya tidak bersamaan dengan kuliah wajib mereka. <i>Huruf miring</i>: kelasnya belum selesai dijadwalkan. Mata kuliah pilihan dihitung untuk semester 5 ke atas.</p>
      <div class="jd-alat"><p class="jd-hitung ${tutup ? "warn" : ""}" style="margin:0">${tutup ? `<b>${tutup}</b> dari ${semua} kombinasi tertutup: semua kelasnya bersamaan dengan kuliah wajib mereka.` : semua ? `Semua ${semua} kombinasi terbuka.` : "Belum ada yang bisa diperiksa."}</p>${tutup ? '<label class="cek"><input type="checkbox" id="ulHanya"> Hanya yang tertutup</label>' : ""}</div><div id="ulIsi">${isi(false)}</div>`);
    w.addEventListener("change", (e) => { if (e.target.id === "ulHanya") $("#ulIsi", w).innerHTML = isi(e.target.checked); });
    w.addEventListener("click", (e) => { const b = e.target.closest("[data-ke]"); if (b) { J.tutupModal(); lihat(b.dataset.ke); } });
  };
})();
