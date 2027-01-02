/* ==========================================================================
   Okupansi Ruang — penghitung (tanpa DOM, bisa diuji dengan node: supabase/tests/uji_okupansi.js)
   --------------------------------------------------------------------------
   Okupansi = menit terpakai / menit tersedia.
     Tersedia : jam hitung (bawaan 07.00–19.00) x hari yang dihitung (bawaan Senin–Sabtu). Sama untuk semua ruang.
     Terpakai : gabungan pesanan di ruang itu yang jatuh di jam hitung. Dua pesanan yang bertumpuk dihitung sekali,
                jadi tidak pernah lewat 100%. Pemakaian di luar jam/hari hitung dilaporkan terpisah (luar).
   Kategori kegiatan dikenali dari nama acaranya (kategori()), kecuali yang sudah dibetulkan manual (D.kategori).
   Data: RPC pesanruang.okupansi(dari, sampai).
   ========================================================================== */
(function (akar, pabrik) { if (typeof module === "object" && module.exports) module.exports = pabrik(); else akar.Okupansi = pabrik(); })(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  const KATEGORI = [["kuliah", "Kuliah"], ["praktikum", "Praktikum & tutorial"], ["ujian", "UTS & UAS"], ["sidang", "Sidang & seminar"], ["rapat", "Rapat & koordinasi"],
    ["acara", "Pelatihan & acara"], ["bimbingan", "Bimbingan & riset"], ["lainnya", "Lainnya"]].map(([id, nama], i) => ({ id, nama, i }));
  const NO = Object.fromEntries(KATEGORI.map((k) => [k.id, k.i])), LAIN = KATEGORI.length - 1;
  const kunci = (s) => String(s || "").replace(/\s+/g, " ").trim().toLowerCase();

  /* Urutan pemeriksaan penting: kata pertama lebih menentukan daripada kata di tengah ("Rapat persiapan UAS" = rapat, bukan ujian). */
  const ILMIAH = /\b(bimbingan|skripsi|tesis|disertasi|prgg|riset|penelitian|riim)\b/;
  const ATURAN = [
    ["kuliah", /^\[\s*kuliah|^(metodologi|proposal) penelitian\b/],
    ["rapat", /^(persiapan\s+)?(rapat|rkd|rkt|rkf|rapim|pleno)\b/],
    ["acara", /\b(kmtg|katdesi|alumni|webinar|seminar (nasional|internasional|publik)|kuliah (umum|tamu)|sertifikasi|ujikom|uji kompetensi)\b/],
    ["bimbingan", /^(bimbingan|pengerjaan|konsultasi)\b/],
    ["bimbingan", /^(koordinasi|diskusi|monitoring|evaluasi|pertemua[nm]|kerja kelompok|progres\w*)\b.*\b(bimbingan|skripsi|tesis|prgg|riset|penelitian|riim)\b/, /\b(seminar|sidang|ujian|kurikulum|kerja ?sama)\b/],
    ["sidang", /\b(sidang|pendadaran|sempro|semhas|promosi doktor|yudisium|responsi (kp|kerja prakti[ke]k?)|ujian .*\b(skripsi|tesis|disertasi)\b|ujian (tertutup|terbuka|seminar|proposal|skripsi|tesis|disertasi|komprehensif|kualifikasi)|seminar (proposal|akhir|hasil|kemajuan))\b|^seminar\b/],
    ["rapat", /^(koordinasi|diskusi|pertemua[nm]|meeting|monev|monitoring|paparan|presentasi|audiensi|review|pembahasan|evaluasi|revisi|koreksi|penyusunan|penandatanganan|penyerahan|pengarahan|briefing)\b/],
    ["praktikum", /\b(tutorial|praktikum|praktek|praktik|prak|pr|responsi|asistensi)\b|\((pengarahan|briefing)\)/],
    ["acara", /\b(pelatihan|workshop|lokakarya|training|bimtek|sosialisasi|talk ?show|kunjungan|visitasi|wisuda|lomba|kompetisi|challenges?|fair|expo|inisiasi|syawalan|halal ?bi ?halal|buka (puasa|bersama)|catering|dekorasi|konsumsi|transit|latihan|gladi|dies|info ?day|interview|wawancara|open bidding|temu|gathering|pionir|technical meeting)\b/],
    ["lainnya", /\b(maintenance|perbaikan|perawatan|instalasi|setting|videotron|pengambilan vid\w+)\b/],
    ["ujian", /\b(uts|uas|ujian|remid\w*|remedial|kuis)\b/],
    ["kuliah", /^(kuliah|kelas|teori|perkuliahan)\b|\b(pengg?anti|pindah ruang|kelas maju)\b|^iup\s?[1-8]\b|^[1-8]\s?(iup\b|[a-d]\b)|^[1-8]\s?(?=[a-z]{3})|\s(s2|s3|s2 mbr)$/],
    ["rapat", /\b(rapat|koordinasi|diskusi|pertemuan|monitoring|paparan|presentasi)\b/],
    ["bimbingan", ILMIAH],
    ["acara", /\b(tamu|kkn|lkmm|ldk|pembekalan|pelepasan|penerimaan)\b/],
  ];
  function kategori(acara, berulang) {
    const s = kunci(acara);
    if (berulang && /\s(s2|s3|s2 mbr)$/.test(s)) return "kuliah";                              // "Seminar 1 S2 MBR" dari Simulasi Jadwal adalah mata kuliah
    const x = ATURAN.find(([, re, kecuali]) => re.test(s) && !(kecuali && kecuali.test(s)));
    if (x) return x[0];
    return berulang || /\s(kelas\s)?([a-d]|iup)$/.test(s) ? "kuliah" : "lainnya";      // pesanan mingguan tanpa kata kunci = nama mata kuliah
  }

  /* ------------------------------------------------------------------ tanggal (selalu UTC supaya tidak bergeser zona waktu) */
  const MS = 864e5, ms = (t) => Date.parse(`${t}T00:00:00Z`), iso = (n) => new Date(n).toISOString().slice(0, 10);
  const geserHari = (t, n) => iso(ms(t) + n * MS), dow = (t) => new Date(ms(t)).getUTCDay() || 7;      // 1 = Senin … 7 = Minggu
  const bulanKe = (t, n) => { const [y, m] = t.split("-").map(Number); return iso(Date.UTC(y, m - 1 + n, 1)); };
  const akhirBulan = (awal, n) => geserHari(bulanKe(awal, n), -1);

  /** Periode baku yang memuat tanggal t. Tiga bulan dan semester mengikuti tahun ajaran (mulai Agustus), jadi 1 semester = 2 x 3 bulan. */
  function periode(jenis, t) {
    const [y, m] = t.split("-").map(Number), b1 = `${t.slice(0, 7)}-01`, sejak = (m + 4) % 12;          // bulan ke- sejak Agustus (0–11)
    if (jenis === "hari") return { dari: t, sampai: t };
    if (jenis === "minggu") { const a = geserHari(t, 1 - dow(t)); return { dari: a, sampai: geserHari(a, 6) }; }
    if (jenis === "bulan") return { dari: b1, sampai: akhirBulan(b1, 1) };
    const n = { tiga: 3, semester: 6, tahun: 12 }[jenis], a = bulanKe(b1, -(sejak % n)), ta = sejak <= 4 ? y : y - 1;
    return { dari: a, sampai: akhirBulan(a, n), ta: `${ta}/${ta + 1}`, gasal: sejak < 6 };
  }
  /** Tanggal acuan periode berikutnya/sebelumnya (arah ±1). */
  const geser = (jenis, t, arah) => (jenis === "hari" ? geserHari(t, arah) : jenis === "minggu" ? geserHari(t, 7 * arah) : bulanKe(periode(jenis, t).dari, { bulan: 1, tiga: 3, semester: 6, tahun: 12 }[jenis] * arah));

  /* ------------------------------------------------------------------ data */
  function siapkan(D) {
    const nol = ms(D.dari), hari = new Map(), kat = new Map();
    const katAcara = (a, u) => { const k = a * 2 + u; if (!kat.has(k)) kat.set(k, NO[(D.kategori || {})[kunci(D.acara[a])]] ?? NO[kategori(D.acara[a], !!u)]); return kat.get(k); };
    D.pesanan.forEach(([r, h, m, s, a, u, p]) => { const x = { r, m, s, a, k: katAcara(a, u), p }; if (!hari.has(h)) hari.set(h, []); hari.get(h).push(x); });
    return { dari: D.dari, sampai: D.sampai, acara: D.acara, ruang: D.ruang.map(([kode, nama, kelompok, kapasitas, aktif], i) => ({ i, kode, nama, kelompok, kapasitas, aktif })),
      di: (t) => hari.get(Math.round((ms(t) - nol) / MS)) || [] };
  }
  /** Banyaknya hari yang ada pesanannya di rentang itu (untuk menilai apakah periode pembanding punya data). */
  const hariBerisi = (X, dari, sampai) => { let n = 0; for (let t = dari; t <= sampai; t = geserHari(t, 1)) if (X.di(t).length) n++; return n; };

  /** S = { dari, sampai, mulai, selesai (menit), sabtu, libur: Set tanggal yang dilewati | null, ruang: [nomor ruang], butir: "jam"|"hari"|"minggu" } */
  function hitung(X, S) {
    const lama = S.selesai - S.mulai, j0 = Math.floor(S.mulai / 60), j1 = Math.ceil(S.selesai / 60), nj = j1 - j0, pakaiRuang = new Map(S.ruang.map((r, i) => [r, i])), nr = S.ruang.length;
    const sel0 = () => new Float64Array(7 * nj);
    const R = S.ruang.map((r) => ({ ruang: X.ruang[r], pakai: 0, luar: 0, kat: new Float64Array(KATEGORI.length), sel: sel0(), acara: new Map(), hari: 0, orang: 0, menitOrang: 0, kali: 0 }));
    const perHari = new Int32Array(7), sel = sel0(), bersama = new Float64Array(nr + 1), tren = [], puncak = { n: 0 };
    let nHari = 0;
    for (let t = S.dari; t <= S.sampai; t = geserHari(t, 1)) {
      const w = dow(t), buka = w < 7 && (w < 6 || S.sabtu) && !(S.libur && S.libur.has(t)), isi = X.di(t), ujung = [], sampaiMenit = new Map();
      if (buka) { nHari++; perHari[w - 1]++; }
      const kb = S.butir === "jam" ? null : S.butir === "minggu" ? geserHari(t, 1 - w) : t;
      let b = kb && tren.length && tren[tren.length - 1].id === kb ? tren[tren.length - 1] : null;
      if (kb && buka) { if (!b) { b = { id: kb, dari: t, sampai: t, pakai: 0, sedia: 0 }; tren.push(b); } b.sampai = t; b.sedia += lama * nr; }
      for (const p of isi) {                                                                          // sudah urut jam mulai dari database
        const i = pakaiRuang.get(p.r); if (i === undefined) continue;
        const x = R[i], a = Math.max(p.m, S.mulai, sampaiMenit.get(i) || 0), z = Math.min(p.s, S.selesai);
        x.luar += buka ? Math.max(0, Math.min(p.s, S.mulai) - p.m) + Math.max(0, p.s - Math.max(p.m, S.selesai)) : p.s - p.m;
        if (!buka || z <= a) continue;
        const n = z - a; if (!sampaiMenit.has(i)) x.hari++; sampaiMenit.set(i, z);
        x.pakai += n; x.kat[p.k] += n; x.kali++; ujung.push([a, 1], [z, -1]);
        const e = x.acara.get(p.a) || { menit: 0, kali: 0, k: p.k }; e.menit += n; e.kali++; x.acara.set(p.a, e);
        if (p.p > 0) { x.orang += p.p * n; x.menitOrang += n; }
        for (let j = Math.floor(a / 60); j * 60 < z; j++) { const q = Math.min(z, j * 60 + 60) - Math.max(a, j * 60), c = (w - 1) * nj + j - j0; x.sel[c] += q; sel[c] += q; }
        if (b) b.pakai += n;
      }
      if (buka) {                                                                                     // berapa ruang terpakai pada saat yang sama
        ujung.sort((p, q) => p[0] - q[0] || p[1] - q[1]); let n = 0, kini = S.mulai;
        for (const [m, d] of ujung) { bersama[n] += m - kini; kini = m; n += d; if (n > puncak.n) Object.assign(puncak, { n, t, m }); }
        bersama[n] += S.selesai - kini;
      }
    }
    const sedia = nHari * lama, pakai = R.reduce((n, x) => n + x.pakai, 0), kat = new Float64Array(KATEGORI.length);
    const sediaSel = new Float64Array(7 * nj); for (let w = 0; w < 7; w++) for (let j = 0; j < nj; j++) sediaSel[w * nj + j] = perHari[w] * (Math.min(S.selesai, (j0 + j + 1) * 60) - Math.max(S.mulai, (j0 + j) * 60));
    const tersibuk = (xs, n) => { let c = -1, v = 0; xs.forEach((m, i) => { const o = sediaSel[i] ? m / sediaSel[i] / n : 0; if (o > v + 1e-9) { v = o; c = i; } }); return c < 0 ? null : { hari: Math.floor(c / nj) + 1, jam: j0 + (c % nj), okupansi: v }; };
    R.forEach((x) => {
      x.okupansi = sedia ? x.pakai / sedia : 0; x.kat.forEach((m, k) => { kat[k] += m; }); x.sibuk = tersibuk(x.sel, 1);
      let d = -1; x.kat.forEach((m, k) => { if (m > 0 && (d < 0 || m > x.kat[d])) d = k; }); x.dominan = d;
      x.peserta = x.menitOrang ? x.orang / x.menitOrang : null; x.kursi = x.peserta != null && x.ruang.kapasitas ? x.peserta / x.ruang.kapasitas : null;
    });
    if (S.butir === "jam") for (let j = 0; j < nj; j++) { let p = 0, q = 0; for (let w = 0; w < 7; w++) { p += sel[w * nj + j]; q += sediaSel[w * nj + j] * nr; } tren.push({ id: `${j0 + j}`, jam: j0 + j, pakai: p, sedia: q }); }
    return { R, hari: nHari, perHari, lama, sedia, pakai, total: sedia * nr, okupansi: sedia && nr ? pakai / (sedia * nr) : 0, kat, sel, sediaSel, j0, nj, nr, bersama, puncak, tren, sibuk: nr ? tersibuk(sel, nr) : null };
  }
  /** Gabungan kegiatan dari beberapa ruang: [{ a: no acara, menit, kali, k, ruang: [kode] }], terlama lebih dulu. */
  function kegiatan(R) {
    const m = new Map();
    R.forEach((x) => x.acara.forEach((e, a) => { const g = m.get(a) || { a, menit: 0, kali: 0, k: e.k, ruang: [] }; g.menit += e.menit; g.kali += e.kali; g.ruang.push(x.ruang.kode); m.set(a, g); }));
    return [...m.values()].sort((p, q) => q.menit - p.menit);
  }
  return { KATEGORI, LAIN, kunci, kategori, periode, geser, geserHari, dow, siapkan, hitung, hariBerisi, kegiatan };
});
