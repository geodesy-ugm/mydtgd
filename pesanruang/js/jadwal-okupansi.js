/* ==========================================================================
   Simulasi Jadwal — perkiraan okupansi ruang tiap simulasi kuliah (tombol "Okupansi" di baris simulasi)
   --------------------------------------------------------------------------
   Jadwal dianggap sama tiap minggu sepanjang masa kuliah, jadi cukup satu minggu yang dihitung (okupansi-hitung.js, penghitung yang sama
   dengan dashboard Okupansi Ruang). Angka 1 semester = jam kuliah x banyaknya tanggal kuliah (tanpa minggu UTS dan hari libur),
   dibagi seluruh hari kerja Agu–Jan atau Feb–Jul. Hanya kuliah dan briefing praktikum; ujian, rapat, dan sidang tidak termasuk.
   ========================================================================== */
(function () {
  "use strict";
  const U = window.PR, J = window.Jadwal, A = window.JadwalAturan, O = window.Okupansi, { esc } = U, $ = (s, r = document) => r.querySelector(s);
  const SENIN = "2027-02-01", HARI = ["", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"];                     // minggu contoh: yang dipakai hanya nama harinya
  const JAM = { penuh: ["07.00–19.00, Senin–Sabtu", 420, 1140, true], kerja: ["07.00–17.00, Senin–Jumat", 420, 1020, false] };
  const RUANG = { kuliah: "Ruang kuliah", lab: "Laboratorium", sidang: "Ruang sidang", semua: "Semua ruang" };
  const menit = (t) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5)), persen = (x) => `${(x * 100).toLocaleString("id-ID", { minimumFractionDigits: 1, maximumFractionDigits: 1 })}%`;

  /** Okupansi satu susunan (Map kotak → {h, s, r, a}) di ruang departemen. Hasil okupansi-hitung.js untuk seminggu, ditambah .semester (0–1). */
  function perkirakan(K, pos, kelompok, [, mulai, selesai, sabtu]) {
    const ruang = [...K.ruang.values()].filter((r) => !r.luar && !r.bebas && r.aktif), no = new Map(ruang.map((r, i) => [r.kunci, i])), pesanan = [];
    pos.forEach((p, key) => {
      const b = K.blok.get(key); if (!b || !p) return;
      const [a, z] = A.waktuBlok(K, b, p).map(menit), x = K.slot[p.s - 1];
      if (no.has(p.r)) pesanan.push([no.get(p.r), p.h - 1, a, z, 0, 1, b.kuota]);
      if (p.a && no.has(`D:${p.a}`)) pesanan.push([no.get(`D:${p.a}`), p.h - 1, menit(x.mulai), menit(x.selesai), 1, 1, b.kuota]);
    });
    const X = O.siapkan({ dari: SENIN, sampai: O.geserHari(SENIN, 5), kategori: {}, acara: ["Kuliah", "Briefing praktikum"], ruang: ruang.map((r) => [r.kode, r.nama, r.kelompok, r.kapasitas, true]), pesanan: pesanan.sort((p, q) => p[1] - q[1] || p[2] - q[2]) });
    const h = O.hitung(X, { dari: SENIN, sampai: O.geserHari(SENIN, 5), mulai, selesai, sabtu, libur: null, butir: "hari", ruang: X.ruang.filter((r) => kelompok === "semua" || r.kelompok === kelompok).map((r) => r.i) });
    const c = K.D.semester, libur = new Set((c.libur || []).map((l) => l.t)), per = O.periode("semester", c.kuliah_mulai); let jam = 0, hari = 0;
    for (let t = per.dari; t <= per.sampai; t = O.geserHari(t, 1)) {
      const w = O.dow(t); if (w === 7 || (w === 6 && !sabtu)) continue; hari++;
      if (t >= c.kuliah_mulai && t <= c.kuliah_selesai && !(t >= c.uts_mulai && t <= c.uts_selesai) && !libur.has(t)) for (let j = 0; j < h.nj; j++) jam += h.sel[(w - 1) * h.nj + j];
    }
    const diSini = new Set(h.R.map((r) => `D:${r.ruang.kode}`)); let pertemuan = 0; pos.forEach((p, key) => { if (p && diSini.has(p.r) && K.blok.has(key)) pertemuan++; });
    return { ...h, pertemuan, semester: h.nr && hari ? jam / (h.nr * hari * h.lama) : 0, per };
  }

  J.halaman.okupansi = () => {
    const st = { ruang: "kuliah", jam: "penuh" }, pilih = (id, isi, kini) => `<select id="${id}">${Object.entries(isi).map(([v, t]) => `<option value="${v}"${v === kini ? " selected" : ""}>${Array.isArray(t) ? t[0] : t}</option>`).join("")}</select>`;
    const w = J.modal("Perkiraan okupansi ruang", '<div id="okuIsi"></div>') || $("#modalIsi"), wadah = $("#okuIsi");
    function gambar() {
      const K = J.K, kini = J.sim("kuliah"), xs = J.D.simulasi.filter((s) => s.jenis === "kuliah").map((s) => ({ s, h: perkirakan(K, s.pos, st.ruang, JAM[st.jam]) })), h0 = xs[0].h, bln = (t) => U.BULAN[Number(t.slice(5, 7)) - 1].slice(0, 3);
      const nama = (s) => `${esc(s.nama)}${s.final ? " (final)" : ""}`, kls = (s) => (s === kini ? ' class="kini"' : ""), puncak = (h) => [...h.R].sort((a, b) => b.okupansi - a.okupansi)[0];
      wadah.innerHTML = `<div class="jd-oku-atur"><label>Ruang ${pilih("okuRuang", RUANG, st.ruang)}</label><label>Jam hitung ${pilih("okuJam", JAM, st.jam)}</label></div>
        <p class="muted">Jadwal dianggap sama tiap minggu. Tersedia ${h0.sedia / 60} jam per ruang dalam seminggu. Hanya kuliah dan briefing praktikum; ujian, rapat, dan sidang tidak termasuk.</p>
        ${h0.nr ? `<div class="jd-oku-gulir"><table class="jd-oku"><thead><tr><th>Simulasi</th><th>Selama masa kuliah</th><th>1 semester penuh (${bln(h0.per.dari)}–${bln(h0.per.sampai)})</th><th>Ruang terpadat</th><th>Jam tersibuk</th><th>Terbanyak bersamaan</th><th>Pertemuan di ruang ini</th></tr></thead><tbody>
          ${xs.map(({ s, h }) => `<tr${kls(s)}><td>${nama(s)}</td><td><b>${persen(h.okupansi)}</b></td><td>${persen(h.semester)}</td><td>${h.pakai ? `${esc(puncak(h).ruang.nama)}, ${persen(puncak(h).okupansi)}` : "–"}</td><td>${h.sibuk ? `${HARI[h.sibuk.hari]} ${U.pad(h.sibuk.jam)}.00, ${persen(h.sibuk.okupansi)}` : "–"}</td><td>${h.puncak.n} dari ${h.nr} ruang</td><td>${h.pertemuan} dari ${K.blok.size}${s.pos.size < K.blok.size ? `, ${K.blok.size - s.pos.size} belum diletakkan` : ""}</td></tr>`).join("")}</tbody></table></div>
        <h3>Tiap ruang, selama masa kuliah</h3><div class="jd-oku-gulir"><table class="jd-oku"><thead><tr><th>Ruang</th>${xs.map(({ s }) => `<th${kls(s)}>${nama(s)}</th>`).join("")}</tr></thead><tbody>
          ${h0.R.map((r, i) => `<tr><td>${esc(r.ruang.nama)} <small>${r.ruang.kapasitas ? `${r.ruang.kapasitas} kursi` : ""}</small></td>${xs.map(({ s, h }) => `<td${kls(s)}><span class="jd-oku-batang"><i style="width:${h.R[i].okupansi * 100}%"></i></span>${persen(h.R[i].okupansi)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>
        <p class="muted kecil">Jumlah jam kuliah semua simulasi sama bila seluruh pertemuannya sudah diletakkan. Rata-ratanya berbeda karena ada kelas yang ditaruh di SGLC, lapangan, atau jenis ruang lain.</p>` : '<p class="jd-kosong">Tidak ada ruang dengan jenis ini.</p>'}`;
    }
    wadah.addEventListener("change", (e) => { if (e.target.id === "okuRuang") st.ruang = e.target.value; else if (e.target.id === "okuJam") st.jam = e.target.value; else return; const id = e.target.id; gambar(); $(`#${id}`).focus(); });
    gambar(); return w;
  };
  J.perkirakanOkupansi = (s, kelompok = "kuliah", jam = "penuh") => perkirakan(J.K, s.pos, kelompok, JAM[jam]);
})();
