/* ============================================================
   Susun otomatis — dialog di papan kuliah dan papan UTS/UAS (MyDTGD 2.0)
   Menghitungnya di Web Worker (jadwal-susun-mesin.js). Hasil baru dipasang ke papan setelah disetujui, dan bisa diurungkan.
   ============================================================ */
(function () {
  "use strict";
  const J = window.Jadwal, A = window.JadwalAturan, { esc } = window.PR, { $ } = J;
  const VERSI = new URL(document.currentScript.src).search;                  // ?v=… dari jadwal.html diteruskan ke worker, supaya mesinnya tidak tertinggal di cache

  /** sim: simulasi yang sedang dibuka; letak: Map letaknya; semua: [kunci]; nama(kunci): teks; pasang(perubahan): dipasang sebagai satu langkah urung. */
  J.halaman.susun = ({ sim, letak, semua, nama, pasang }) => {
    const kuliah = sim.jenis === "kuliah", satuan = kuliah ? "pertemuan" : "ujian", ada = semua.filter((k) => letak.has(k)), kunci = ada.filter((k) => letak.get(k).k).length, kosong = semua.length - ada.length, D = J.D;
    const masih = ada.length > kunci;                                       // ada kotak tak terkunci di papan: perlu memilih
    let kerja = null, ulang = !kosong;
    const berhenti = () => { if (kerja) kerja.terminate(); kerja = null; };
    const w = J.modal("Susun otomatis", '<div id="susunIsi"></div>', { sempit: true, tutup: berhenti }), isi = $("#susunIsi", w);

    function awal() {
      const pilih = (v, judul, ket, mati) => `<label class="jd-pilih${mati ? " mati" : ""}"><input type="radio" name="cara" value="${v}" ${(v === "ulang") === ulang ? "checked" : ""} ${mati ? "disabled" : ""}><span><b>${judul}</b><small>${ket}</small></span></label>`;
      isi.innerHTML = `<p>Sistem mengisi papan ${esc(sim.nama)} menurut semua aturan dan urutan prioritas di Aturan jadwal. Hasilnya tetap bisa digeser, dikunci, dan diurungkan.</p>
        ${masih ? `<div role="radiogroup" aria-label="Yang disusun">${pilih("isi", `Isi yang belum dijadwalkan (${kosong} ${satuan})`, kosong ? "Yang sudah ada di papan tidak dipindah." : "Semua sudah ada di papan.", !kosong)}${pilih("ulang", `Susun ulang semuanya (${semua.length - kunci} ${satuan})`, kunci ? `${kunci} kotak yang terkunci tetap di tempatnya.` : "Kunci dulu kotak yang tidak boleh pindah.")}</div>` : kunci ? `<p class="muted">${kunci} kotak yang terkunci tetap di tempatnya.</p>` : ""}
        <p class="muted kecil">Ada permintaan jam dari dosen? Letakkan dulu kotaknya di papan lalu kunci, sisanya menyesuaikan.</p>
        <div class="jd-kaki-form"><button type="button" class="btn-mini" data-tutup>Batal</button><button type="button" class="btn-mini primer besar" id="susunMulai">Susun sekarang</button></div>`;
    }
    const keadaan = (s) => (s.keras === undefined ? "Meletakkan kotak satu per satu…" : s.keras + s.lunak + s.imbauan ? `Sejauh ini: ${[[s.keras, "bentrok"], [s.lunak, "perlu perhatian"], [s.imbauan, "imbauan"]].filter((x) => x[0]).map((x) => x.join(" ")).join(", ")}. Mencari yang lebih baik…` : "Semua aturan terpenuhi. Merapikan hari dan ruang…");
    function jalan() {
      isi.innerHTML = `<div class="jd-maju" aria-hidden="true"><i></i></div><p id="susunTeks" role="status">Menyiapkan…</p><div class="jd-kaki-form"><button type="button" class="btn-mini" data-tutup>Batal</button><button type="button" class="btn-mini" id="susunCukup" disabled>Cukup, pakai yang terbaik</button></div>`;
      const gagal = (x) => { berhenti(); isi.innerHTML = `<p>Penyusun tidak bisa dijalankan${x ? ` (${esc(x)})` : ""}. Muat ulang halaman dengan Ctrl+F5, lalu coba lagi.</p><div class="jd-kaki-form"><button type="button" class="btn-mini" data-tutup>Tutup</button></div>`; };
      try { kerja = new Worker(`js/jadwal-susun-mesin.js${VERSI}`); } catch (e) { gagal(e.message); return; }
      kerja.onerror = (e) => { e.preventDefault(); gagal(e.message); };
      kerja.onmessage = ({ data }) => {
        if (data.tipe === "selesai") { berhenti(); hasil(data); return; }
        $("#susunTeks", w).textContent = keadaan(data); $(".jd-maju i", w).style.width = `${Math.round(6 + data.maju * 91)}%`; $("#susunCukup", w).disabled = data.keras === undefined;
      };
      const dasar = J.D.simulasi.find((s) => s.jenis === "kuliah" && s.final) || J.sim("kuliah");
      kerja.postMessage({ jenis: sim.jenis, ulang, awal: new Map(ada.map((k) => [k, letak.get(k)])), izin: sim.izinSet, aturan: kuliah ? null : J.aturanUjian(sim), letakKuliah: kuliah || !dasar ? new Map() : dasar.pos,
        D: { semester: D.semester, mk: D.mk, dosen: D.dosen, ruang: D.ruang, ruang_luar: D.ruang_luar, kelas: D.kelas, slot: D.slot } });
    }
    function hasil({ letak: baru, sisa }) {
      const jadi = new Map(ada.filter((k) => !ulang || letak.get(k).k).map((k) => [k, letak.get(k)])); baru.forEach(([k, p]) => jadi.set(k, p));
      const h = kuliah ? A.periksa(J.K, jadi, sim.izinSet) : A.periksaUjian(J.K, J.unit, jadi, J.aturanUjian(sim), sim.izinSet), per = new Map();
      [...h.keras, ...h.lunak, ...h.imbauan].forEach((m) => { const a = A.PETA_ATURAN.get((kuliah ? "" : "u_") + m.jenis); per.set(a, (per.get(a) || 0) + 1); });
      const TK = { 3: ["keras", "bentrok"], 2: ["lunak", "perlu perhatian"], 1: ["imbau", "imbauan"] }, tk = (a) => (h.keras.some((m) => m.jenis === a.id.replace("u_", "")) ? 3 : h.lunak.some((m) => m.jenis === a.id.replace("u_", "")) ? 2 : 1);
      isi.innerHTML = `<p class="jd-hitung${sisa.length || h.keras.length ? " warn" : ""}"><b>${baru.length} dari ${baru.length + sisa.length} ${satuan} mendapat tempat.</b> ${per.size ? "Yang belum terpenuhi:" : "Semua aturan terpenuhi."}</p>
        ${per.size ? `<ul class="jd-sisa">${[...per].sort((a, b) => a[0].urut - b[0].urut).map(([a, n]) => `<li class="${TK[tk(a)][0]}"><b>${n}</b> ${esc(a.nama)} <small>${TK[tk(a)][1]}</small></li>`).join("")}</ul>` : ""}
        ${sisa.length ? `<p>Tidak ada tempat yang memenuhi aturan wajib untuk: ${esc(A.daftar(sisa.slice(0, 8).map(nama), sisa.length > 8 ? "" : "dan"))}${sisa.length > 8 ? `, dan ${sisa.length - 8} lainnya` : ""}. Tetap di daftar Belum dijadwalkan.</p>` : ""}
        <p class="muted kecil">Papan belum berubah. Setelah dipasang, periksa dan geser yang perlu, atau tekan Urungkan untuk kembali.</p>
        <div class="jd-kaki-form"><button type="button" class="btn-mini" data-tutup>Batal</button><button type="button" class="btn-mini" id="susunMulai">Cari susunan lain</button>${baru.length ? '<button type="button" class="btn-mini primer besar" id="susunPasang">Pasang ke papan</button>' : ""}</div>`;
      const p = $("#susunPasang", w); if (!p) return; p.focus();
      p.addEventListener("click", () => { J.tutupModal(); pasang([...baru, ...(ulang ? sisa.filter((k) => letak.has(k)).map((k) => [k, null]) : [])]); J.toast(`${baru.length} ${satuan} dipasang ke papan.`); });
    }
    w.addEventListener("change", (e) => { if (e.target.name === "cara") ulang = e.target.value === "ulang"; });
    w.addEventListener("click", (e) => { if (e.target.closest("#susunMulai")) jalan(); else if (e.target.closest("#susunCukup")) { e.target.closest("#susunCukup").disabled = true; kerja.postMessage("berhenti"); } });
    awal();
  };
  /** Tombol di kepala daftar "Belum dijadwalkan" (dipakai kedua papan): dua cara mengisi papan. */
  J.tombolSusun = (sisa) => `<div class="laci-isi-papan"><button type="button" class="btn-mini${sisa ? " primer" : ""}" data-aksi="susun">Susun otomatis</button><button type="button" class="tautan" data-aksi="ambil">Ambil dari semester lain</button></div>`;
  J.hidupkanLaci = (laci, pilihan) => laci.addEventListener("click", (e) => { const a = e.target.closest("[data-aksi]"); if (!a) return; if (a.dataset.aksi === "susun") J.halaman.susun(pilihan()); else if (a.dataset.aksi === "ambil") J.halaman.ambil(pilihan().sim.jenis); });
})();
