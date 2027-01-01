/* ==========================================================================
   Simulasi Jadwal — langkah akhir: pilih simulasi final, terbitkan ke Pesan Ruang, unduh Excel untuk SIMASTER
   Terbit = menyamakan Pesan Ruang dengan simulasi final (RPC jd_terbitkan). Dipakai bersama oleh jadwal kuliah, UTS, dan UAS.
   ========================================================================== */
(function () {
  "use strict";
  const J = window.Jadwal, A = window.JadwalAturan, U = window.PR;
  const { esc, dariIso } = U, { $, $$ } = J;
  const opsi = { tandai: J.bacaLokal("tandai", true), pulihkan: false };

  /* ================================================================== data untuk tabel & Excel */
  const jam = (t) => t.replace(":", ".");
  const urutMk = (a, b) => A.PROGRAM.indexOf(a.program) - A.PROGRAM.indexOf(b.program) || (a.ke || 99) - (b.ke || 99) || (a.kode < b.kode ? -1 : a.kode > b.kode ? 1 : 0);
  /** Satu baris per pertemuan, urut program, semester, MK, kelas: urutan yang enak untuk diketik ke SIMASTER. */
  function daftarKuliah(s) {
    const K = J.K;
    return [...K.blok.values()].sort((a, b) => urutMk(a.m, b.m) || (a.jenis === b.jenis ? 0 : a.jenis === "teori" ? -1 : 1) || (a.label < b.label ? -1 : a.label > b.label ? 1 : a.ke - b.ke)).map((b) => {
      const p = s.pos.get(b.key), k = K.kelas.get(b.kelas), r = p && p.r ? K.ruang.get(p.r) : null, w = p ? A.waktuBlok(K, b, p).map(jam) : ["", ""];   // MK bersama FT: jam fakultas
      return { b, p, program: J.PROGRAM[b.m.program], smt: b.m.ke || "", kode: b.m.kode, nama: b.m.nama, kurikulum: Number(b.m.kurikulum.split("-").pop()) || b.m.kurikulum, jenis: b.jenis === "teori" ? "Teori" : "Praktikum", kelas: b.label,
        sks: b.jenis === "teori" ? b.m.sks_teori : b.m.sks_praktikum, kuota: b.kuota, hari: p ? A.HARI[p.h] : "", mulai: w[0], selesai: w[1],
        ruang: p ? (r ? (r.lengkap || r.nama) : "Belum ada ruang") : "Belum dijadwalkan", kapasitas: r && r.kapasitas ? r.kapasitas : "", dosen: b.dosen.map((d) => K.dosen.get(d)), luar: k.luar || "" };
    });
  }
  function daftarUjian(s) {
    const K = J.K, at = J.aturanUjian(s);
    return [...J.unit.values()].map((u) => ({ u, p: s.uji.get(u.id) })).sort((a, b) => ((a.p ? a.p.t + a.p.i : "9") < (b.p ? b.p.t + b.p.i : "9") ? -1 : (a.p ? a.p.t + a.p.i : "9") > (b.p ? b.p.t + b.p.i : "9") ? 1 : urutMk(a.u.m, b.u.m))).map(({ u, p }) => {
      const ss = p && at.sesi[p.i - 1];
      return { u, p, tanggal: p ? U.tglPendek(dariIso(p.t)) : "Belum dijadwalkan", hari: p ? U.HARI[dariIso(p.t).getDay()] : "", mulai: ss ? jam(ss[0]) : "", selesai: ss ? jam(ss[1]) : "", kode: u.m.kode, nama: u.m.nama, program: J.PROGRAM[u.m.program], smt: u.m.ke || "", kelas: u.kelas.map((k) => k.label).join(", "),
        peserta: u.kuota, ruang: p ? p.r.map((r) => { const x = K.ruang.get(r); return x ? (x.lengkap || x.nama) : r.slice(2); }).join(", ") || "Belum ada ruang" : "", dosen: u.dosen.map((d) => K.dosen.get(d)) };
    });
  }
  const KOLOM_KULIAH = [["Program", "program", 10], ["Semester", "smt", 9], ["Kode MK", "kode", 14], ["Mata kuliah", "nama", 44], ["Kurikulum", "kurikulum", 10], ["Jenis", "jenis", 10], ["Kelas", "kelas", 7], ["SKS", "sks", 5], ["Kuota", "kuota", 7], ["Hari", "hari", 9], ["Mulai", "mulai", 7], ["Selesai", "selesai", 8], ["Ruang", "ruang", 22], ["Kapasitas", "kapasitas", 10]];
  const KOLOM_UJIAN = [["Tanggal", "tanggal", 14], ["Hari", "hari", 9], ["Mulai", "mulai", 7], ["Selesai", "selesai", 8], ["Program", "program", 10], ["Semester", "smt", 9], ["Kode MK", "kode", 14], ["Mata kuliah", "nama", 44], ["Kelas", "kelas", 12], ["Peserta", "peserta", 9], ["Ruang", "ruang", 26]];

  const gayaKolom = (k) => (k[2] <= 10 ? "tengah" : "sel");                 // kolom pendek (kelas, SKS, jam) di tengah
  function lembarDaftar(nama, judul, kolom, xs, dosenMaks, pakaiLuar) {
    const kep = [...kolom.map((k) => k[0]), ...Array.from({ length: dosenMaks }, (_, i) => `Dosen ${i + 1}`), ...(pakaiLuar ? ["Dosen luar"] : [])].map((v) => ({ v, g: "kepala" })), akhir = window.JadwalXlsx.kol(kep.length);
    return { nama, lebar: [...kolom.map((k) => k[2]), ...Array(dosenMaks).fill(30), ...(pakaiLuar ? [16] : [])], beku: "A4", saring: `A3:${akhir}${xs.length + 3}`,
      baris: [[{ v: judul, g: "judul" }], [], kep, ...xs.map((x) => [...kolom.map((q) => ({ v: x[q[1]], g: gayaKolom(q) })), ...Array.from({ length: dosenMaks }, (_, i) => ({ v: x.dosen[i] ? `${x.dosen[i].kode} ${x.dosen[i].nama}` : "", g: "sel" })), ...(pakaiLuar ? [{ v: x.luar, g: "sel" }] : [])])] };
  }
  /** Lembar matriks seperti Excel lama: baris ruang per hari, kolom 12 slot, kotak berwarna menurut angkatan. */
  function lembarMatriks(s, judul) {
    const K = J.K, baris = [[{ v: judul, g: "judul" }], []], gabung = [], tinggi = {}, putus = [], k = window.JadwalXlsx.kol, GRUP = ["kuliah", "lab", "sidang", "lainnya", "luar"];
    const hari = [1, 2, 3, 4, 5, 6].filter((h) => h < 6 || [...s.pos.values()].some((p) => p.h === 6));
    const tebal = (x) => x.t.split("\n").reduce((n, t) => n + Math.ceil(t.length / (15 * (x.e - x.s + 1))), 0);       // perkiraan jumlah baris teks di kotak
    hari.forEach((h) => {
      const awal = baris.length + 1; if (awal > 3) putus.push(awal - 1);
      baris.push([{ v: A.HARI[h], g: "hari" }, { v: "Ruang", g: "kepala" }, { v: "Kap.", g: "kepala" }, ...K.slot.map((x) => ({ v: `${jam(x.mulai)}–${jam(x.selesai)}`, g: "kepala" }))]); tinggi[awal] = 28;
      const ruang = [...K.ruang.values()].filter((r) => r.kelompok === "kuliah" || r.kelompok === "lab" || [...s.pos.values()].some((p) => p.r === r.kunci || p.a === r.kode)).sort((a, b) => GRUP.indexOf(a.kelompok) - GRUP.indexOf(b.kelompok)).map((r) => [r.kunci, r.lengkap || r.nama, r.kapasitas]);
      ruang.push([null, "Belum ada ruang", null]);
      ruang.forEach(([kunci, nama, kap]) => {
        const xs = []; s.pos.forEach((p, key) => { const b = K.blok.get(key); if (!b || p.h !== h) return; if ((p.r || null) === kunci) xs.push({ b, s: p.s, e: p.s + b.lama - 1, t: `${b.judul}\n${J.kodeDosen(b.dosen) || K.kelas.get(b.kelas).luar || ""}${A.jamBlok(K, b, p) === A.rentangJam(K, p.s, b.lama) ? "" : `\n${A.jamBlok(K, b, p)}`}` }); if (p.a && `D:${p.a}` === kunci) xs.push({ b, s: p.s, e: p.s, t: `Pengarahan ${b.judul}` }); });
        if (!kunci && !xs.length) return;
        xs.sort((a, b) => a.s - b.s); const lajur = [[]]; xs.forEach((x) => { const l = lajur.find((y) => !y.length || y[y.length - 1].e < x.s); if (l) l.push(x); else lajur.push([x]); });
        lajur.forEach((l) => {
          const n = baris.length + 1, b = [{ v: "", g: "hari" }, { v: nama, g: "ruang" }, { v: kap ?? "", g: "tengah" }, ...K.slot.map((x) => ({ v: "", g: K.tutup.has(h * 100 + x.no) ? "mati" : "kosong" }))];
          l.forEach((x) => { const w = J.kelasWarna(x.b.m); for (let i = x.s; i <= x.e; i++) b[i + 2] = { v: i === x.s ? x.t : "", g: w }; if (x.e > x.s) gabung.push(`${k(x.s + 3)}${n}:${k(x.e + 3)}${n}`); });
          baris.push(b); tinggi[n] = l.length ? Math.max(28, 12 * Math.max(...l.map(tebal)) + 4) : 17;
        });
      });
      gabung.push(`A${awal}:A${baris.length}`); baris.push([]);
    });
    return { nama: "Matriks", lebar: [5, 20, 6, ...Array(12).fill(13)], baris, gabung, tinggi, putus, beku: "D1" };
  }
  function lembarPapanUjian(s, judul) {
    const at = J.aturanUjian(s), per = new Map(), baris = [[{ v: judul, g: "judul" }], [], [{ v: "Tanggal", g: "kepala" }, ...at.sesi.map((x) => ({ v: `${jam(x[0])}–${jam(x[1])}`, g: "kepala" }))]], tinggi = {};
    daftarUjian(s).filter((x) => x.p).forEach((x) => { const k = `${x.p.t}|${x.p.i}`; if (!per.has(k)) per.set(k, []); per.get(k).push(`${J.kelasUnit(x.u)} ${x.nama}: ${x.ruang}`); });
    [...new Set([...s.uji.values()].map((p) => p.t))].sort().forEach((t) => { const xs = at.sesi.map((_, i) => (per.get(`${t}|${i + 1}`) || []).join("\n")); baris.push([{ v: J.hariTgl(t), g: "ruang" }, ...xs.map((v) => ({ v, g: "sel" }))]); tinggi[baris.length] = Math.max(18, Math.min(400, 14 * Math.max(...xs.map((x) => x.split("\n").reduce((n, y) => n + Math.ceil(y.length / 62), 0))) + 4)); });
    return { nama: "Papan", lebar: [22, ...at.sesi.map(() => 58)], baris, tinggi, beku: "B4" };
  }
  /** Kelas yang bisa diambil mahasiswa yang mengulang atau lintas semester (sama dengan dialog "Cek mengulang"). */
  function lembarMengulang(s, judul) {
    const baris = [[{ v: judul, g: "judul" }], [{ v: "Isi kotak = kelas yang jamnya tidak bersamaan dengan kuliah wajib mahasiswa di kolom itu. (A) = kelas A belum selesai dijadwalkan.", g: "catatan" }]];
    J.tabelMengulang(s).forEach((t) => {
      baris.push([], [...["Program", "Semester", "Kode MK", "Mata kuliah", "Sifat"], ...t.kolom.map((k) => `Mahasiswa ${k}`)].map((v) => ({ v, g: "kepala" })));
      t.baris.forEach((r) => baris.push([{ v: J.PROGRAM[t.program], g: "tengah" }, { v: r.m.ke, g: "tengah" }, { v: r.m.kode, g: "tengah" }, { v: r.nama, g: "sel" }, { v: J.SIFAT[r.m.sifat], g: "tengah" },
        ...t.kolom.map((k) => { const x = r.sel[k]; return x ? { v: x.bisa.length ? x.bisa.map((c) => (c.belum ? `(${c.label})` : c.label)).join(", ") : "Tidak bisa", g: x.bisa.length ? "tengah" : "salah" } : { v: "", g: "mati" }; })]));
    });
    return { nama: "Mengulang", lebar: [9, 9, 14, 44, 13, ...Array(8).fill(12)], baris, beku: "E1" };
  }
  const muatXlsx = () => new Promise((ok, gagal) => { if (window.JadwalXlsx) { ok(); return; } const s = document.createElement("script"); s.src = "js/jadwal-xlsx.js"; s.onload = ok; s.onerror = () => gagal(new Error("Modul Excel gagal dimuat. Periksa koneksi lalu coba lagi.")); document.head.append(s); });
  async function unduh(s) {
    try {
      await muatXlsx();
      const c = J.D.semester, jenis = s.jenis === "kuliah" ? "Jadwal Kuliah" : `Jadwal ${J.JENIS[s.jenis]}`, judul = `${jenis} ${c.label}, Departemen Teknik Geodesi FT UGM (${s.nama}${s.final ? ", final" : ", belum final"})`;
      let lembar;
      if (s.jenis === "kuliah") {
        const xs = daftarKuliah(s), n = Math.max(1, ...xs.map((x) => x.dosen.length)), per = [];
        xs.filter((x) => x.p).forEach((x) => x.dosen.forEach((d) => per.push({ ...x, kd: d.kode, nd: d.nama, h: x.p.h, s: x.p.s })));
        per.sort((a, b) => (a.kd < b.kd ? -1 : a.kd > b.kd ? 1 : a.h - b.h || a.s - b.s));
        lembar = [lembarMatriks(s, judul), lembarDaftar("Untuk SIMASTER", judul, KOLOM_KULIAH, xs, n, xs.some((x) => x.luar)), lembarDaftar("Per dosen", judul, [["Kode", "kd", 10], ["Nama dosen", "nd", 40], ["Hari", "hari", 9], ["Mulai", "mulai", 7], ["Selesai", "selesai", 8], ["Mata kuliah", "nama", 44], ["Program", "program", 10], ["Semester", "smt", 9], ["Kelas", "kelas", 7], ["Jenis", "jenis", 10], ["Ruang", "ruang", 22]], per, 0, false), lembarMengulang(s, `Mata kuliah yang bisa diulang atau diambil semester lain, ${c.label} (${s.nama})`)];
      } else { const xs = daftarUjian(s); lembar = [lembarPapanUjian(s, judul), lembarDaftar("Untuk SIMASTER", judul, KOLOM_UJIAN, xs, Math.max(1, ...xs.map((x) => x.dosen.length)), false)]; }
      const a = document.createElement("a"); a.href = URL.createObjectURL(window.JadwalXlsx.buat(lembar));
      a.download = `${jenis} ${c.label.replace("/", "-")} ${s.nama}.xlsx`.replace(/[\\/:*?"<>|]/g, "-"); document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 4000);
    } catch (e) { J.toast(J.galat(e), "bad"); }
  }
  J.unduhExcel = unduh; J.daftarKuliah = daftarKuliah;

  /* ================================================================== halaman */
  function ringkasTerbit(jenis) {
    const c = J.D.semester;
    if (jenis !== "kuliah") return `Tiap ujian menjadi satu agenda di Pesan Ruang, tercatat di semua ruangnya. Ruang SGLC dan luar departemen tidak ikut.`;
    const n = c.libur.filter((l) => l.t >= c.kuliah_mulai && l.t <= c.kuliah_selesai && !(l.t >= c.uts_mulai && l.t <= c.uts_selesai)).length;
    return `Tiap pertemuan menjadi agenda berulang mingguan dari ${J.tgl(c.kuliah_mulai)} sampai ${J.tgl(c.kuliah_selesai)}, dilewati selama UTS (${J.tgl(c.uts_mulai)} sampai ${J.tgl(c.uts_selesai)})${n ? ` dan ${n} hari libur` : ""}. Ruang SGLC dan luar departemen tidak ikut.`;
  }
  async function pratinjau(s, wadah) {
    let h;
    try { h = await U.rpc("jd_terbitkan", { p_simulasi: s.id, p_simpan: false, p_opsi: opsi }); } catch (e) { wadah.innerHTML = `<p class="jd-hitung warn">${esc(J.galat(e))}</p>`; return; }
    if (!document.contains(wadah)) return;
    if (!h.ok) { wadah.innerHTML = `<p class="jd-hitung warn">Simulasi final ini kini punya ${h.bentrok.length} bentrok, kemungkinan karena dosen, kuota, kelas, atau aturan diubah setelah difinalkan. Buka kembali simulasinya, bereskan, lalu finalkan lagi.</p>`; return; }
    const sama = !h.tambah && !h.hapus, ada = J.D.terbit[s.jenis];
    wadah.innerHTML = `<ul class="jd-selisih"><li class="tambah"><b>${h.tambah.toLocaleString("id-ID")}</b>agenda akan ditambahkan</li><li class="kurang"><b>${h.hapus.toLocaleString("id-ID")}</b>agenda lama akan dihapus</li><li><b>${h.tetap.toLocaleString("id-ID")}</b>sudah sama</li></ul>
      ${h.manual ? `<p class="jd-hitung">${h.manual} agenda terbitan pernah diubah langsung di Pesan Ruang dan dibiarkan apa adanya.</p>` : ""}
      ${h.dihapus_manual ? `<p class="jd-hitung">${h.dihapus_manual} pertemuan pernah dihapus langsung di Pesan Ruang dan tidak dikembalikan. <label class="cek" style="display:inline-flex"><input type="checkbox" id="tPulih" ${opsi.pulihkan ? "checked" : ""}> Kembalikan juga</label></p>` : ""}
      ${h.bentrok.length ? `<details class="jd-hitung warn" open><summary><b>${h.bentrok.length} pertemuan tidak bisa diterbitkan karena ruangnya sudah dipesan</b></summary><div class="jd-bungkus" style="margin-top:8px;max-height:260px;overflow-y:auto"><table class="jd-tabel padat"><thead><tr><th>Tanggal</th><th>Jam</th><th>Ruang</th><th>Jadwal</th><th>Sudah dipesan untuk</th></tr></thead><tbody>${h.bentrok.slice(0, 200).map((b) => `<tr><td>${esc(J.hariTgl(b.tanggal))}</td><td>${jam(b.mulai)}–${jam(b.selesai)}</td><td>${esc(b.ruang)}</td><td>${esc(b.acara)}</td><td>${esc(b.dengan)}</td></tr>`).join("")}</tbody></table></div><p class="kecil">Pesanan orang lain tidak pernah dihapus. Selesaikan di Pesan Ruang, lalu terbitkan lagi; yang lain tetap bisa terbit sekarang.</p></details>` : ""}
      ${s.terbit_at ? `<p class="muted kecil">Terakhir terbit ${esc(J.waktu(s.terbit_at))}${s.terbit_oleh ? ` oleh ${esc(s.terbit_oleh)}` : ""}.</p>` : ""}
      ${J.ubah ? `<label class="cek"><input type="checkbox" id="tTandai" ${opsi.tandai ? "checked" : ""}> ${s.jenis === "kuliah" ? "Jadwal mengajar" : "Jadwal ujian"} muncul di Pengingat portal dosen pengampunya</label>
      <div class="aksi-baris"><button type="button" class="btn-mini primer besar" id="tTerbit" ${sama ? "disabled" : ""}>${sama ? "Pesan Ruang sudah sama" : "Terbitkan ke Pesan Ruang"}</button>${ada ? `<button type="button" class="btn-mini bahaya" id="tTarik">Tarik dari Pesan Ruang</button>` : ""}<a class="btn-mini" href="./" target="_blank" rel="noopener">Lihat Agenda Ruang</a></div>` : ""}`;
    wadah.onchange = (e) => { if (e.target.id === "tTandai") { opsi.tandai = e.target.checked; J.simpanLokal("tandai", opsi.tandai); } else if (e.target.id === "tPulih") { opsi.pulihkan = e.target.checked; pratinjau(s, wadah); } };
    wadah.onclick = async (e) => {
      if (e.target.id === "tTerbit") {
        if (!await J.tanya("Terbitkan ke Pesan Ruang?", `${h.tambah.toLocaleString("id-ID")} agenda ditambahkan${h.hapus ? ` dan ${h.hapus.toLocaleString("id-ID")} agenda terbitan lama dihapus` : ""}. Agenda ini langsung terlihat semua orang di Pesan Ruang dan layar TV. Email tidak dikirim.`, "Terbitkan")) return;
        J.swal({ title: "Menerbitkan…", allowOutsideClick: false, showConfirmButton: false, didOpen: () => Swal.showLoading() });
        const r = await J.panggil("jd_terbitkan", { p_simulasi: s.id, p_simpan: true, p_opsi: opsi }); Swal.close();
        if (r && r.ok) { J.toast(`${r.tambah.toLocaleString("id-ID")} agenda terbit di Pesan Ruang.`, "ok"); opsi.pulihkan = false; await J.muat(); }
      } else if (e.target.id === "tTarik") {
        if (!await J.tanya("Tarik dari Pesan Ruang?", `${ada.toLocaleString("id-ID")} agenda ${J.JENIS[s.jenis]} mulai hari ini dihapus dari Pesan Ruang. Yang pernah diubah langsung di Pesan Ruang dibiarkan. Simulasinya tidak berubah.`, "Tarik agenda", true)) return;
        const r = await J.panggil("jd_tarik", { p_semester: J.D.semester.kode, p_jenis: s.jenis });
        if (r) { J.toast(`${r.dihapus.toLocaleString("id-ID")} agenda ditarik${r.manual ? `, ${r.manual} dibiarkan karena pernah diubah manual` : ""}.`, "ok"); await J.muat(); }
      }
    };
  }
  J.halaman.terbit = async (root, jenis) => {
    const xs = J.D.simulasi.filter((s) => s.jenis === jenis), f = xs.find((s) => s.final), kata = jenis === "kuliah" ? "pertemuan" : "ujian", nama = jenis === "kuliah" ? "jadwal kuliah" : `jadwal ${J.JENIS[jenis]}`;
    if (!xs.length) { root.innerHTML = `<div class="jd-pesan"><h2>Belum ada simulasi ${jenis === "kuliah" ? "" : J.JENIS[jenis]}</h2><p>Buat dan isi simulasinya di langkah sebelumnya.</p></div>`; return; }
    const unduhan = f || J.sim(jenis);
    root.innerHTML = `<div class="jd-terbit">
      <section><h2>Simulasi final</h2><p>Pilih satu simulasi sebagai ${nama} ${esc(J.D.semester.label)} yang dipakai. Hasil final inilah yang diketik ke SIMASTER.</p>
        <div class="jd-bungkus"><table class="jd-tabel"><thead><tr><th>Simulasi</th><th>Terisi</th><th>Bentrok</th><th>Perhatian</th><th>Imbauan</th><th>Dibolehkan</th><th>Terakhir diubah</th><th></th></tr></thead><tbody>${xs.map((s) => {
          const kurang = s.jumlah - s.terpasang;
          return `<tr><td><strong>${esc(s.nama)}</strong>${s.final ? ' <span class="badge ok">Final</span>' : ""}</td><td>${s.terpasang} dari ${s.jumlah}${kurang ? `<small>${kurang} ${kata} belum diletakkan</small>` : ""}</td><td><span class="badge ${s.hasil.keras.length ? "bad" : "ok"}">${s.hasil.keras.length}</span></td><td>${s.hasil.lunak.length}</td><td>${s.hasil.imbauan.length}</td><td>${s.hasil.dibolehkan.length}</td><td>${esc(J.waktu(s.diubah))}${s.pengubah ? `<small>${esc(s.pengubah)}</small>` : ""}</td>
            <td class="aksi"><button type="button" class="btn-mini" data-buka="${s.id}">Buka papan</button> ${J.ubah ? (s.final ? `<button type="button" class="btn-mini" data-lepas="${s.id}">Buka kembali</button>` : `<button type="button" class="btn-mini primer" data-final="${s.id}" ${s.hasil.keras.length || !s.terpasang ? `disabled title="${s.terpasang ? "Bereskan bentroknya dulu" : "Papan masih kosong"}"` : ""}>Jadikan final</button>`) : ""}</td></tr>`;
        }).join("")}</tbody></table></div></section>
      <section><h2>Terbitkan ke Pesan Ruang</h2><p>${esc(ringkasTerbit(jenis))}</p><div id="tIsi">${f ? '<span class="muted">Membandingkan dengan Pesan Ruang…</span>' : `<p class="jd-hitung">Jadikan satu simulasi final dulu.${J.D.terbit[jenis] ? ` ${J.D.terbit[jenis].toLocaleString("id-ID")} agenda dari terbitan sebelumnya masih ada di Pesan Ruang.` : ""}</p>${J.ubah && J.D.terbit[jenis] ? '<button type="button" class="btn-mini bahaya" id="tTarik0">Tarik dari Pesan Ruang</button>' : ""}`}</div></section>
      <section><h2>Untuk SIMASTER</h2><p>${jenis === "kuliah" ? "Excel berisi matriks ruang per hari seperti yang selama ini dipakai, daftar per mata kuliah untuk diketik ke SIMASTER, jadwal per dosen, dan daftar mata kuliah yang bisa diulang." : "Excel berisi papan ujian dan daftar per mata kuliah untuk diketik ke SIMASTER."} Isinya dari ${esc(unduhan.nama)}${unduhan.final ? "" : " (belum final)"}.</p><button type="button" class="btn-mini primer besar" id="tUnduh">Unduh Excel</button></section></div>`;
    root.firstElementChild.addEventListener("click", async (e) => {
      const b = e.target.closest("[data-buka]"), q = e.target.closest("[data-final]"), l = e.target.closest("[data-lepas]");
      if (b) { J.pilihan[jenis] = b.dataset.buka; J.simpanLokal(`sim.${J.D.semester.kode}.${jenis}`, b.dataset.buka); J.ke(jenis === "kuliah" ? { langkah: "plot" } : { bagian: "plot" }); }
      else if (l) { J.pilihan[jenis] = l.dataset.lepas; J.aksiSimulasi("buka", jenis); }
      else if (q) {
        const s = xs.find((x) => x.id === q.dataset.final), kurang = s.jumlah - s.terpasang, tanpa = s.jenis === "kuliah" ? [...s.pos].filter(([k, p]) => !p.r && J.K.blok.has(k)).length : [...s.uji].filter(([k, p]) => !p.r.length && J.unit.has(k)).length, tutup = s.hasil.lunak.filter((m) => m.jenis === "ulang").length;
        const ket = [kurang && `${kurang} ${kata} belum diletakkan.`, tanpa && `${tanpa} ${kata} belum punya ruang, jadi tidak ikut terbit.`, tutup && `${tutup} ${jenis === "kuliah" ? "pilihan mengulang tertutup karena jamnya bersamaan dengan kuliah wajib (lihat Cek mengulang di papan)" : "ujian menyulitkan mahasiswa yang mengulang"}.`, f && `${esc(f.nama)} tidak lagi final.`].filter(Boolean).join(" ");
        if (!await J.tanya(`Jadikan ${esc(s.nama)} final?`, ket || "Semua sudah terisi dan tidak ada bentrok.", "Jadikan final")) return;
        await J.Antre.tuntas();
        const h = await J.panggil("jd_final", { p_simulasi: s.id, p_final: true });
        if (!h) return;
        if (!h.ok) J.swal({ icon: "error", title: "Belum bisa final", text: `Masih ada ${h.bentrok.length} bentrok di data terbaru. Muat ulang lalu periksa daftar bentroknya.` });
        else J.toast(`${s.nama} menjadi final.`, "ok");
        J.pilihan[jenis] = s.id; await J.muat();
      } else if (e.target.id === "tUnduh") unduh(unduhan);
      else if (e.target.id === "tTarik0" && await J.tanya("Tarik dari Pesan Ruang?", `${J.D.terbit[jenis].toLocaleString("id-ID")} agenda ${J.JENIS[jenis]} mulai hari ini dihapus dari Pesan Ruang.`, "Tarik agenda", true)) { const r = await J.panggil("jd_tarik", { p_semester: J.D.semester.kode, p_jenis: jenis }); if (r) { J.toast(`${r.dihapus.toLocaleString("id-ID")} agenda ditarik.`, "ok"); await J.muat(); } }
    });
    if (f) pratinjau(f, $("#tIsi"));
  };
})();
