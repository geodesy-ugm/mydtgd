/* ==========================================================================
   SIPINTAS v2 — Kemah Kerja: Monitoring Progress & presensi (28 Des 2026)
   --------------------------------------------------------------------------
   * Dibuat oleh sipintas-kk.js: window.SipintasKKMonitoring(api, kk). Rute:
       #/kk/monitoring                 progres semua kelompok
       #/kk/monitoring/presensi        presensi massal per kelompok + rekap
       #/kk/monitoring/<kelompok_id>   satu kelompok: isi progres per tanggal + riwayat
   * Data hanya lewat RPC kk_monitoring*, kk_presensi, kk_simpan_*, kk_hapus_progres, kk_atur_jadwal.
   * Hak isi (dosen yang bertugas pada tanggal itu) dijaga server; di sini hanya menentukan
     tombol dan pilihan tanggal yang ditampilkan.
   * Angka progres KUMULATIF per tanggal. Hitungan di formulir hanya pratinjau; yang disimpan dan
     ditampilkan berasal dari kolom terhitung di database (rumusnya harus sama: persenUkur, persenKerangka, dhSelisih).
   ========================================================================== */
(function () {
  "use strict";

  /* ---------------------------------------------------------------- tanggal ("YYYY-MM-DD", tanpa zona waktu) */
  const HARI = ["Min", "Sen", "Sel", "Rab", "Kam", "Jum", "Sab"];
  const HARI_PANJANG = ["Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"];
  const BULAN = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"];
  const ms = (iso) => Date.parse(iso + "T00:00:00Z");
  const urai = (iso) => { const [y, m, d] = iso.split("-").map(Number); return { y, m, d, w: new Date(ms(iso)).getUTCDay() }; };
  const tambahHari = (iso, n) => new Date(ms(iso) + n * 864e5).toISOString().slice(0, 10);
  const selisihHari = (a, b) => Math.round((ms(b) - ms(a)) / 864e5);
  const tglPendek = (iso) => { const t = urai(iso); return `${t.d} ${BULAN[t.m - 1]}`; };
  const tglHari = (iso) => `${HARI[urai(iso).w]}, ${tglPendek(iso)}`;
  const rentang = (a, b) => {
    const x = urai(a), y = urai(b);
    if (x.y !== y.y) return `${tglPendek(a)} ${x.y} – ${tglPendek(b)} ${y.y}`;
    return x.m === y.m ? `${x.d}–${tglPendek(b)} ${y.y}` : `${tglPendek(a)} – ${tglPendek(b)} ${y.y}`;
  };
  /** [1] → "1", [1, 2] → "1 dan 2", [1, 2, 3] → "1, 2, dan 3". */
  const gabung = (a) => a.length < 3 ? a.join(" dan ") : `${a.slice(0, -1).join(", ")}, dan ${a[a.length - 1]}`;
  /** Tanggal dalam jadwal, urut, masing-masing SEKALI. shift = shift yang bertugas: satu, atau dua pada hari pergantian. */
  function daftarTanggal(jadwal) {
    const m = {};
    jadwal.forEach((j) => { for (let t = j.mulai; t <= j.selesai; t = tambahHari(t, 1)) (m[t] ||= []).push(j.shift); });
    return Object.keys(m).sort().map((t) => ({ tgl: t, shift: m[t] }));
  }
  /** Tanggal berurutan dengan shift yang sama menjadi satu kelompok: Shift 1 | Shift 1 & 2 | Shift 2 | … */
  const perShift = (hari) => hari.reduce((a, t) => {
    const g = a[a.length - 1];
    if (g && g.shift.join() === t.shift.join()) g.hari.push(t); else a.push({ shift: t.shift, hari: [t] });
    return a;
  }, []);
  /** Kesalahan urutan jadwal (aturan yang sama dijaga server: kk_atur_jadwal), atau null. Shift boleh beririsan: hari pergantian. */
  function masalahJadwal(jadwal) {
    for (let i = 0; i < jadwal.length; i++) {
      const j = jadwal[i], dulu = jadwal[i - 1];
      if (j.selesai < j.mulai) return `Tanggal selesai Shift ${j.shift} lebih awal daripada tanggal mulainya.`;
      if (selisihHari(j.mulai, j.selesai) > 30) return `Shift ${j.shift} lebih dari 31 hari. Periksa kembali tanggalnya.`;
      if (dulu && j.mulai <= dulu.mulai) return `Shift ${j.shift} harus dimulai setelah Shift ${dulu.shift} dimulai.`;
      if (dulu && j.selesai <= dulu.selesai) return `Shift ${j.shift} harus selesai setelah Shift ${dulu.shift} selesai.`;
    }
    return null;
  }

  /* ---------------------------------------------------------------- angka */
  const kosong = (v) => v === null || v === undefined || v === "";
  const ribu = (v, desimal = 2) => kosong(v) ? "—" : Number(v).toLocaleString("id-ID", { maximumFractionDigits: desimal });
  /** 99,9% tidak dibulatkan menjadi 100%: "100%" hanya bila benar-benar selesai. */
  const persen = (v) => kosong(v) ? "—" : v > 0 && v < 1 ? "<1%" : `${v >= 100 ? 100 : Math.min(99, Math.round(v))}%`;
  /** "26,25" / "26.25" → 26.25; dengan ribuan: "49.326" → 49326, "1:49326" → 49326. Kosong → null, bukan angka → NaN. */
  function bacaAngka(teks, ribuan) {
    let t = String(teks ?? "").replace(/\s/g, "").replace(/−/g, "-");
    if (!t) return null;
    if (ribuan) t = t.replace(/^1[:/]/, "").replace(/[.,](?=\d{3}(\D|$))/g, "");
    t = t.replace(",", ".");
    return /^-?\d+(\.\d+)?$/.test(t) ? Number(t) : NaN;
  }
  /** Persen titik terukur: rerata % poligon dan % cabang; tanpa titik cabang = % poligon saja. */
  function persenUkur(poligon, cabang, poligonUkur, cabangUkur) {
    if (!(poligon > 0)) return null;
    const p = (poligonUkur || 0) / poligon;
    return 100 * (cabang > 0 ? (p + (cabangUkur || 0) / cabang) / 2 : p);
  }
  /** Progres KKH atau KKV, sama dengan private.kk_persen_kerangka (termasuk pembulatan 2 desimalnya): separuh dari titik terukur, separuh dari
      hitungan yang memenuhi toleransi (KKH: sudut dan linier; KKV: ∆h). 100% hanya bila semua titik terukur dan semua hitungannya memenuhi. */
  function persenKerangka(ukur, ...memenuhi) {
    if (ukur === null) return null;
    const p = Math.min(100, ukur) / 2 + 50 * memenuhi.filter(Boolean).length / memenuhi.length;
    return Math.round(100 * p + 1e-6) / 100;
  }
  /** Selisih beda tinggi pergi + pulang dalam mm, sama dengan kolom dh_selisih. Diukur bolak-balik, jadi seharusnya 0; sisanya kesalahan ukur yang tidak
      boleh lebih dari 12 mm √D. Dijumlahkan sebagai bilangan bulat 0,001 mm supaya selisih yang tepat di batas tidak meleset karena pembulatan. */
  const dhSelisih = (pergi, pulang) => kosong(pergi) || kosong(pulang) ? null : (Math.round(pergi * 1000) + Math.round(pulang * 1000)) / 1000;

  const SHIFT = { 1: "Kerangka kontrol", 2: "Detil", 3: "Plotting dan uji peta" };
  const STATUS = { H: "Hadir", T: "Terlambat", S: "Sakit", I: "Izin", A: "Tanpa keterangan" };
  const KODE = Object.keys(STATUS);

  window.SipintasKKMonitoring = function buatMonitoringKK(api, kk) {
    const { h, $, toast, dialog, pesanError, tampil, memuat, halamanError, kepala, kembali, pager, potong, tgl, q, SP } = api;
    const { KR, isiUlang, stK, daftarPeriode, pilihPeriode, periodePeta, KUNCI_PETA, formDialog, unduhCsv, petaLokasiDialog, badgePolut, setUbah } = kk;
    const M = (p = "") => KR("/monitoring" + p);
    /** Di mode "Lihat sebagai dosen biasa" admin melihat halaman seperti dosen (isAdmin = false), walau server mengenalinya sebagai admin. */
    const sebagaiAdmin = (d) => d.admin && api.flags().isAdmin;
    const tglPanjang = (iso) => `${HARI_PANJANG[urai(iso).w]}, ${tgl(iso)}`;
    const batang = (p) => h("span", { class: "bar-progres" }, h("i", null, h("span", { style: { width: `${Math.min(100, Number(p) || 0)}%` } })), h("b", { text: persen(p) }));
    const cek = (ok, teks) => h("span", { class: "kk-cek " + (kosong(ok) ? "" : ok ? "ok" : "bad"), title: kosong(ok) ? "Belum dihitung" : ok ? "Memenuhi" : "Tidak memenuhi" }, teks);
    const memenuhi = (ok) => h("span", { class: "badge " + (kosong(ok) ? "dim" : ok ? "ok" : "bad"), text: kosong(ok) ? "Belum dihitung" : ok ? "Memenuhi" : "Tidak memenuhi" });
    const selStatus = (s) => h("span", { class: "kk-st" + (s ? " st-" + s : ""), title: s ? STATUS[s] : "Belum diisi", text: s === "H" ? "✓" : s || "" });

    /* ---------------------------------------------------------------- jadwal */
    /** Kalimat posisi hari ini terhadap jadwal. */
    function posisiHari(d) {
      if (!d.jadwal.length) return null;
      const semua = daftarTanggal(d.jadwal), i = semua.findIndex((t) => t.tgl === d.hari_ini);
      if (i >= 0) return `Hari ke-${i + 1} dari ${semua.length}, Shift ${gabung(semua[i].shift)}.`;
      const berikut = d.jadwal.find((j) => j.mulai > d.hari_ini);
      if (!berikut) return `Pelaksanaan selesai ${tgl(semua[semua.length - 1].tgl)}.`;
      return `Shift ${berikut.shift} dimulai ${tglPanjang(berikut.mulai)}, ${selisihHari(d.hari_ini, berikut.mulai)} hari lagi.`;
    }
    const teksJadwal = (jadwal) => jadwal.length ? jadwal.map((j) => `Shift ${j.shift}: ${rentang(j.mulai, j.selesai)}`).join(" · ") : "Belum diatur";
    const ambilJadwal = (periodeId) => q(SP().from("kk_jadwal").select("shift,mulai,selesai").eq("periode_id", periodeId).order("shift"));

    /** Dialog admin: tanggal ketiga shift. Tanggal mulai Shift 1 menggeser sisanya selama belum disentuh. Bawaan: lima tanggal per
        shift, dan tiap shift mulai pada hari terakhir shift sebelumnya (27–31, 31–4, 4–8). */
    async function aturJadwal(periode, onSelesai) {
      let lama;
      try { lama = await ambilJadwal(periode.id); } catch (e) { return toast(pesanError(e), "bad"); }
      const f = [1, 2, 3].flatMap((s) => ["mulai", "selesai"].map((k) => {
        const el = h("input", { class: "input", type: "date", value: (lama.find((j) => j.shift === s) || {})[k] || "" });
        el.addEventListener("input", () => { el.dataset.ubah = "1"; });
        return { s, k, el };
      }));
      const jarak = f.slice(1).map((x, i) => lama.length === 3 ? selisihHari(f[0].el.value, x.el.value) : [4, 4, 8, 8, 12][i]);
      const lengkapi = () => {
        if (!f[0].el.value) return;
        f.slice(1).forEach((x, i) => { if (!x.el.dataset.ubah) x.el.value = tambahHari(f[0].el.value, jarak[i]); });
      };
      f[0].el.addEventListener("input", lengkapi);
      if (!lama.length && periode.tanggal_mulai) { f[0].el.value = periode.tanggal_mulai; lengkapi(); }
      const jadwal = () => [1, 2, 3].map((s) => ({ shift: s, mulai: f[2 * s - 2].el.value, selesai: f[2 * s - 1].el.value }));
      const lengkap = () => f.every((x) => x.el.value);
      // hari pergantian, atau penjelasan bila urutannya salah (di dalam dialog: toast tertutup latar gelapnya)
      const ket = h("output", { class: "kk-pergantian" });
      function periksa() {
        const salah = lengkap() ? masalahJadwal(jadwal()) : null;
        const ganti = !lengkap() || salah ? [] : perShift(daftarTanggal(jadwal())).filter((g) => g.shift.length > 1);
        const teks = ganti.map((g) => { const a = g.hari[0].tgl, b = g.hari[g.hari.length - 1].tgl; return `${tglPendek(a)}${a === b ? "" : ` – ${tglPendek(b)}`} (Shift ${gabung(g.shift)})`; });
        ket.className = "kk-pergantian" + (salah ? " bad" : "");
        ket.textContent = salah || (!lengkap() ? "—" : teks.length ? `${teks.join(", ")}. Pada hari itu dosen kedua shift dapat mengisi.` : "Tidak ada");
        return salah;
      }
      f.forEach((x) => x.el.addEventListener("input", periksa)); periksa();
      const dlg = $("#dialog");
      dlg.classList.add("wide");   // dua kolom: mulai dan selesai tiap shift sebaris
      dlg.addEventListener("close", () => dlg.classList.remove("wide"), { once: true });
      const ok = await formDialog("Jadwal shift", `${periode.nama}. Tanggal ini menentukan dosen shift mana yang bertugas, dan kolom presensi.`,
        [...f.map((x) => [`Shift ${x.s} ${x.k}`, x.el]), ["Hari pergantian", ket, true]], "Simpan jadwal", () => {
          const salah = lengkap() ? periksa() : "Lengkapi keenam tanggal.";
          if (salah) toast(salah, "bad");
          return !salah;
        });
      if (!ok) return;
      const kirim = (hapus) => q(SP().rpc("kk_atur_jadwal", { p_periode_id: periode.id, p_jadwal: jadwal(), p_hapus: hapus }));
      try {
        const r = await kirim(false);
        if (!r.disimpan) {
          const isi = [r.presensi && `${r.presensi} presensi`, r.progres && `${r.progres} catatan progres`].filter(Boolean).join(" dan ");
          const hapus = await dialog({ title: "Ada catatan di luar jadwal baru", danger: true, ok: "Hapus dan simpan jadwal",
            body: `${isi} pada ${r.tanggal.map(tglPendek).join(", ")} tidak termasuk jadwal baru. Bila dilanjutkan, catatan itu dihapus permanen.` });
          if (!hapus) return;
          await kirim(true);
        }
        toast("Jadwal shift tersimpan.", "ok"); onSelesai();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    const tombolJadwal = (periode, onSelesai, kelas = "btn btn-primary btn-sm") => h("button", { class: kelas, type: "button", text: "Atur jadwal shift", on: { click: () => aturJadwal(periode, onSelesai) } });
    const tanpaJadwal = (periode, admin, onSelesai) => h("div", { class: "notice warn" },
      h("span", { text: "Jadwal shift belum diatur, jadi progres dan presensi belum dapat diisi." }), admin ? tombolJadwal(periode, onSelesai) : " Hubungi admin Kemah Kerja.");

    const navHalaman = (aktif) => h("nav", { class: "seg-tabs", "aria-label": "Monitoring Kemah Kerja" },
      [["", "Progres kelompok"], ["/presensi", "Presensi"]].map(([p, t]) => h("a", { href: M(p), class: p === aktif ? "active" : "", "aria-current": p === aktif ? "page" : null, text: t })));

    /** Periode + data awal kedua halaman daftar; pilihan periodenya sama dengan Peta Lokasi. */
    async function bukaPeriode(rpc, ulang) {
      memuat();
      const periode = await daftarPeriode(true), aktif = periodePeta(periode);
      if (!aktif) { tampil(kepala("Kemah Kerja · Monitoring Progress", "Monitoring Progress", "Belum ada periode Kemah Kerja.")); return null; }
      const d = await q(SP().rpc(rpc, { p_periode_id: aktif.id }));
      return { d, aktif, admin: sebagaiAdmin(d),
        pilih: periode.length > 1 ? pilihPeriode(periode, aktif, ulang, KUNCI_PETA) : h("span", { class: "badge dim", text: aktif.nama }) };
    }

    /* ================================================================ PROGRES SEMUA KELOMPOK */
    async function viewRingkasan() {
      const x = await bukaPeriode("kk_monitoring", viewRingkasan);
      if (!x) return;
      const { d, aktif, admin, pilih } = x;
      const milikSaya = (k) => Object.values(k.dosen).some((v) => v.saya);
      const nSaya = d.kelompok.filter(milikSaya).length;
      const s = stK("monitoring", { lingkup: "", cari: "" });
      if (s.periode !== aktif.id) Object.assign(s, { periode: aktif.id, lingkup: nSaya && !admin ? "saya" : "semua", cari: "" });
      if (!nSaya) s.lingkup = "semua";
      const shiftKini = (daftarTanggal(d.jadwal).find((t) => t.tgl === d.hari_ini) || { shift: [] }).shift;
      const rata = (n) => d.kelompok.length ? d.kelompok.reduce((a, k) => a + Number(k["s" + n] || 0), 0) / d.kelompok.length : null;
      const pr = d.presensi_hari_ini;

      const kartuShift = [1, 2, 3].map((n) => {
        const j = d.jadwal.find((v) => v.shift === n);
        return h("div", { class: "kk-shift" + (shiftKini.includes(n) ? " kini" : "") },
          h("div", { class: "split" }, h("b", { text: `Shift ${n}` }), shiftKini.includes(n) ? h("span", { class: "badge", text: "Berjalan" }) : null),
          h("span", { text: SHIFT[n] }), h("span", { class: "muted small", text: j ? rentang(j.mulai, j.selesai) : "Tanggal belum diatur" }), batang(rata(n)));
      });
      if (shiftKini.length) kartuShift.push(h("a", { class: "kk-shift", href: M("/presensi") },
        h("div", { class: "split" }, h("b", { text: "Presensi hari ini" })), h("span", { text: `${pr.terisi} dari ${pr.total} mahasiswa` }),
        h("span", { class: "muted small", text: pr.terisi ? `${pr.hadir} hadir` : "Belum diisi" }), batang(pr.total ? 100 * pr.terisi / pr.total : null)));

      function selShift(k, n) {
        const ds = k.dosen[n], isi = [];
        if (n === 1 && k.kerangka) {
          isi.push(h("div", { class: "muted small", text: `KKH ${persen(k.kerangka.persen_kkh)} · KKV ${persen(k.kerangka.persen_kkv)}` }),
            h("div", { class: "kk-cek-baris" }, cek(k.kerangka.fs_ok, "Sudut"), cek(k.kerangka.fl_ok, "Linier"), cek(k.kerangka.dh_ok, "∆h")));
        }
        if (n === 2 && k.detil) {
          const p = k.detil.poligon;
          isi.push(h("div", { class: "muted small", text: `${ribu(k.detil.titik)} titik` + (kosong(p) ? "" : ` · ${p}${k.kerangka ? "/" + k.kerangka.titik_poligon : ""} poligon`) }));
        }
        if (n === 3 && k.plot) isi.push(h("div", { class: "muted small", text: `${ribu(k.plot.titik)} titik terplot` }));
        if (n === 3 && k.uji) isi.push(h("div", { class: "kk-cek-baris" }, h("span", { class: "kk-cek ok", text: "Uji peta" })));
        return h("td", { class: "kk-mon-sel" + (ds && ds.saya ? " saya" : ""), "data-label": `Shift ${n} · ${SHIFT[n]}` },
          h("div", { class: "kk-mon-atas" }, h("span", { class: "kk-kode", title: ds ? ds.nama : "Dosen belum diatur", text: ds ? ds.kode : "—" }), batang(k["s" + n])), isi);
      }
      const terakhir = (k) => [k.kerangka, k.detil, k.plot, k.uji].filter(Boolean).map((v) => v.tanggal).sort().pop();
      const tbody = h("tbody"), info = h("span", { class: "muted small" });
      const lingkup = nSaya ? h("div", { class: "eks-seg", role: "group", "aria-label": "Kelompok yang ditampilkan" }, [["saya", `Kelompok saya (${nSaya})`], ["semua", `Semua (${d.kelompok.length})`]]
        .map(([v, t]) => h("button", { type: "button", class: s.lingkup === v ? "active" : "", "aria-pressed": String(s.lingkup === v), text: t,
          on: { click: (e) => { s.lingkup = v; [...e.currentTarget.parentElement.children].forEach((b) => { const on = b === e.currentTarget; b.classList.toggle("active", on); b.setAttribute("aria-pressed", String(on)); }); isiTabel(); } } }))) : null;
      function isiTabel() {
        const c = s.cari.trim().toLowerCase();
        const rows = d.kelompok.filter((k) => (s.lingkup === "semua" || milikSaya(k))
          && (!c || [`kel ${k.no}`, `kelompok ${k.no}`, k.lokasi && `lokasi ${k.lokasi}`, ...Object.values(k.dosen).flatMap((v) => [v.kode, v.nama])].some((v) => String(v || "").toLowerCase().includes(c))));
        info.textContent = `${rows.length} dari ${d.kelompok.length} kelompok`;
        isiUlang(tbody, rows.length ? rows.map((k) => {
          const t = terakhir(k);
          return h("tr", { class: "click", on: { click: () => { location.hash = M("/" + k.id); } } },
            h("td", { class: "kk-mon-kel" }, h("a", { href: M("/" + k.id) }, h("b", { text: `Kel ${k.no}` })), k.lokasi ? h("div", { class: "muted small", text: `Lokasi ${k.lokasi}` }) : null),
            [1, 2, 3].map((n) => selShift(k, n)),
            h("td", { class: "nowrap small" + (t ? "" : " muted"), "data-label": "Catatan terakhir", text: t ? tglHari(t) : "Belum ada" }));
        }) : h("tr", null, h("td", { colSpan: 5, class: "muted", text: "Tidak ada kelompok yang cocok." })));
      }

      tampil(kepala("Kemah Kerja · Monitoring Progress", "Monitoring Progress", posisiHari(d), pilih),
        d.dikunci ? h("div", { class: "notice info", text: "Periode ini sudah dikunci; progres hanya dapat dilihat." }) : !d.jadwal.length ? tanpaJadwal(aktif, admin, viewRingkasan) : null,
        navHalaman(""),
        h("div", { class: "kk-shift3" }, kartuShift),
        d.kelompok.length ? [
          h("div", { class: "toolbar" }, lingkup,
            h("input", { class: "input grow", type: "search", placeholder: "Cari kelompok, lokasi, atau dosen…", value: s.cari, "aria-label": "Cari kelompok", on: { input: (e) => { s.cari = e.target.value; isiTabel(); } } }),
            info,
            admin && d.jadwal.length && !d.dikunci ? tombolJadwal(aktif, viewRingkasan, "btn btn-outline btn-sm") : null,
            h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh CSV", on: { click: () => csvProgres(aktif, d.kelompok) } })),
          h("div", { class: "table-wrap" }, h("table", { class: "data kk-mon" },
            h("thead", null, h("tr", null, h("th", { text: "Kelompok" }), [1, 2, 3].map((n) => h("th", { text: `Shift ${n} · ${SHIFT[n]}` })), h("th", { text: "Catatan terakhir" }))), tbody)),
          h("p", { class: "muted small kk-peta-catatan", text: "Klik kelompok untuk melihat rincian atau mengisi progresnya. Kode di tiap shift adalah dosen pembimbingnya. KKH dan KKV: 50% dari titik terukur, 50% dari hitungan yang memenuhi toleransi." }),
        ] : h("div", { class: "empty", text: "Belum ada kelompok pada periode ini." }));
      if (d.kelompok.length) isiTabel();
    }

    function csvProgres(periode, kelompok) {
      const kd = (k, n) => (k.dosen[n] || {}).kode, ya = (v) => kosong(v) ? "" : v ? "Memenuhi" : "Tidak memenuhi", o = (v) => v || {};
      unduhCsv(`Progres Kemah Kerja ${periode.kode.replace("/", "-")}.csv`,
        ["Kelompok", "Lokasi", "Dosen Shift 1", "Dosen Shift 2", "Dosen Shift 3",
          "Tanggal kerangka", "Jumlah titik poligon", "Jumlah titik cabang", "KKH poligon terukur", "KKH cabang terukur", "% KKH", "fs (detik)", "Toleransi sudut (detik)", "Sudut", "fl (1:n)", "Linier",
          "KKV poligon terukur", "KKV cabang terukur", "% KKV", "Beda tinggi pergi (mm)", "Beda tinggi pulang (mm)", "Selisih pergi + pulang (mm)", "12 mm akar D (mm)", "KKV",
          "Tanggal detil", "Titik detil", "% detil", "Titik poligon terpakai", "Tanggal plotting", "Titik terplot", "% plotting",
          "Tanggal uji peta", "Kelompok penguji", "Planimetris: titik uji", "Planimetris: memenuhi", "Planimetris: %", "Planimetris: kelas", "Planimetris: catatan",
          "Elevasi: garis kontur", "Elevasi: titik uji", "Elevasi: memenuhi", "Elevasi: %", "Elevasi: kelas", "Elevasi: catatan", "Atribut"],
        kelompok.map((k) => {
          const a = o(k.kerangka), b = o(k.detil), c = o(k.plot), u = o(k.uji);
          return [k.no, k.lokasi, kd(k, 1), kd(k, 2), kd(k, 3),
            a.tanggal, a.titik_poligon, a.titik_cabang, a.kkh_poligon, a.kkh_cabang, a.persen_kkh, a.fs, a.fs_toleransi, ya(a.fs_ok), a.fl, ya(a.fl_ok),
            a.kkv_poligon, a.kkv_cabang, a.persen_kkv, a.dh_pergi, a.dh_pulang, a.dh_selisih, a.dh_toleransi, ya(a.dh_ok),
            b.tanggal, b.titik, b.persen, b.poligon, c.tanggal, c.titik, c.persen,
            u.tanggal, u.penguji_no, u.plan_titik, u.plan_memenuhi, u.plan_persen, u.plan_kelas, u.plan_catatan, u.elev_kontur, u.elev_titik, u.elev_memenuhi, u.elev_persen, u.elev_kelas, u.elev_catatan, u.atribut_catatan];
        }));
    }

    /* ================================================================ FORMULIR (komponen) */
    let nomorId = 0;
    const kotak = (label, el, bawah) => { el.id = "kkm" + (++nomorId); return h("div", { class: "field" }, h("label", { for: el.id, text: label }), el.dataset.bungkus ? el.parentElement : el, bawah || null); };
    /** Kotak angka yang menerima koma atau titik desimal. Mengembalikan { el, nilai(), pesan(teks, kelas), salah(bool), isi(v) }. */
    function isian(label, awal, { bulat = false, ribuan = false, tanda = false, satuan = "" } = {}) {
      const input = h("input", { class: "input", type: "text", inputmode: bulat ? "numeric" : "decimal", autocomplete: "off" });
      const bawah = h("span", { class: "hint" });
      const isi = (v) => { input.value = kosong(v) ? "" : String(Number(v)).replace(".", ","); };
      isi(awal);
      // papan angka iOS tidak punya tanda minus → tombol ±
      const pm = tanda ? h("button", { type: "button", class: "kk-pm", title: "Ganti tanda plus/minus", "aria-label": `Ganti tanda plus/minus ${label}`, text: "±", on: { click: () => {
        const t = input.value.trim(); if (!t) return input.focus();
        input.value = /^[-−]/.test(t) ? t.slice(1) : "-" + t; input.dispatchEvent(new Event("input", { bubbles: true }));
      } } }) : null;
      if (pm || satuan) { input.dataset.bungkus = "1"; h("div", { class: "kk-isian" }, pm, input, satuan ? h("span", { class: "satuan", text: satuan }) : null); }
      const nilai = () => { const v = bacaAngka(input.value, ribuan || bulat); return v !== null && bulat && !Number.isInteger(v) ? NaN : v; };
      return { el: kotak(label, input, bawah), input, nilai, isi,
        pesan: (teks = "", kelas = "") => { bawah.textContent = teks; bawah.className = "hint" + (kelas ? " " + kelas : ""); },
        salah: (ya) => input.classList.toggle("invalid", !!ya) };
    }
    const pilihan = (label, opsi, awal) => { const input = h("select", { class: "input" }, opsi.map(([v, t]) => h("option", { value: v, text: t, selected: String(awal ?? "") === String(v) }))); return { el: kotak(label, input), input, nilai: () => input.value || null }; };
    const catatan = (label, awal) => { const input = h("textarea", { class: "input", rows: 2, maxLength: 500 }); input.value = awal || ""; const el = kotak(label, input); el.classList.add("span-all"); return { el, input, nilai: () => input.value.trim() || null }; };
    const kelompokIsian = (judul, ...isi) => h("fieldset", { class: "kk-grup" }, h("legend", { text: judul }), isi);
    /** Baris hasil hitungan. bobot = andilnya (%) dalam progres; jumlah = baris hasil akhir kelompok isian itu. */
    const barisHitung = (label, { bobot = 0, jumlah = false } = {}) => {
      const b = h("output");
      return { el: h("div", { class: "kk-hitung" + (jumlah ? " jumlah" : "") }, h("span", null, label, bobot ? [" ", h("small", { class: "muted", text: `bobot ${bobot}%` })] : null), b), isi: (...n) => isiUlang(b, ...n) };
    };

    /** Tiap formulir: { el, baca() → data untuk RPC atau null bila ada yang salah }. ctx: { d, tanggal, sebelum, sesudah } */
    function formKerangka(v, ctx) {
      const f = {
        titik_poligon: isian("Titik poligon", v.titik_poligon, { bulat: true }), titik_cabang: isian("Titik cabang", v.titik_cabang, { bulat: true }),
        kkh_poligon: isian("Poligon terukur", v.kkh_poligon, { bulat: true }), kkh_cabang: isian("Cabang terukur", v.kkh_cabang, { bulat: true }),
        fs: isian("fs", v.fs, { tanda: true, satuan: "″" }), fs_toleransi: isian("Toleransi sudut", v.fs_toleransi, { satuan: "″" }), fl: isian("fl (1 : …)", v.fl, { ribuan: true }),
        kkv_poligon: isian("Poligon terukur", v.kkv_poligon, { bulat: true }), kkv_cabang: isian("Cabang terukur", v.kkv_cabang, { bulat: true }),
        dh_pergi: isian("∆h pergi", v.dh_pergi, { tanda: true, satuan: "mm" }), dh_pulang: isian("∆h pulang", v.dh_pulang, { tanda: true, satuan: "mm" }), dh_toleransi: isian("12 mm √D", v.dh_toleransi, { satuan: "mm" }),
        catatan: catatan("Catatan (opsional)", v.catatan),
      };
      const ukurH = barisHitung("Pengukuran", { bobot: 50 }), sudut = barisHitung("Sudut (|fs| < toleransi)", { bobot: 25 }), linier = barisHitung("Linier (fl > 10.000)", { bobot: 25 }),
        ukurV = barisHitung("Pengukuran", { bobot: 50 }), selisih = barisHitung("Selisih = ∆h pergi + ∆h pulang"), tinggi = barisHitung("∆h (|selisih| ≤ 12 mm √D)", { bobot: 50 }),
        kkh = barisHitung("Progres KKH", { jumlah: true }), kkv = barisHitung("Progres KKV", { jumlah: true }), tanda = h("span", { class: "hint warn" });
      const el = h("div", { class: "kk-form-isi" },
        kelompokIsian("Jumlah titik", h("div", { class: "form-grid" }, f.titik_poligon.el, f.titik_cabang.el)),
        h("div", { class: "kk-form-dua" },
          kelompokIsian("Horizontal (KKH)", h("div", { class: "form-grid" }, f.kkh_poligon.el, f.kkh_cabang.el), ukurH.el,
            h("div", { class: "form-grid" }, f.fs.el, f.fs_toleransi.el, f.fl.el), sudut.el, linier.el, kkh.el),
          kelompokIsian("Vertikal (KKV)", h("div", { class: "form-grid" }, f.kkv_poligon.el, f.kkv_cabang.el), ukurV.el,
            h("div", { class: "form-grid" }, f.dh_pergi.el, f.dh_pulang.el, f.dh_toleransi.el), tanda, selisih.el, tinggi.el, kkv.el)),
        f.catatan.el);
      function hitung() {
        const n = Object.fromEntries(Object.entries(f).filter(([k]) => k !== "catatan").map(([k, x]) => [k, x.nilai()]));
        let salah = 0;
        Object.entries(n).forEach(([k, x]) => { const bad = Number.isNaN(x) || (x < 0 && !["fs", "dh_pergi", "dh_pulang"].includes(k)); f[k].salah(bad); if (bad) salah++; });
        const lebih = (k, batas, nama) => { const ya = n[k] > (batas || 0); f[k].pesan(ya ? `Melebihi jumlah titik ${nama} (${batas || 0})` : kosong(batas) || Number.isNaN(batas) ? "" : `dari ${batas}`, ya ? "bad" : ""); if (ya) { f[k].salah(true); salah++; } };
        ["kkh", "kkv"].forEach((g) => { lebih(g + "_poligon", n.titik_poligon, "poligon"); lebih(g + "_cabang", n.titik_cabang, "cabang"); });
        const saran = n.titik_poligon > 0 ? 10 * Math.sqrt(n.titik_poligon) : null;
        f.fs_toleransi.pesan(saran && kosong(n.fs_toleransi) ? `10″√${n.titik_poligon} = ${ribu(saran)}″` : "");
        const ada = (...x) => x.every((y) => !kosong(y) && !Number.isNaN(y));
        const s = ada(n.dh_pergi, n.dh_pulang) ? dhSelisih(n.dh_pergi, n.dh_pulang) : null;
        const okSudut = ada(n.fs, n.fs_toleransi) ? Math.abs(n.fs) < n.fs_toleransi : null, okLinier = ada(n.fl) ? n.fl > 10000 : null,
          okTinggi = s !== null && ada(n.dh_toleransi) ? Math.abs(s) <= n.dh_toleransi : null;
        const uH = persenUkur(n.titik_poligon, n.titik_cabang, n.kkh_poligon, n.kkh_cabang), uV = persenUkur(n.titik_poligon, n.titik_cabang, n.kkv_poligon, n.kkv_cabang);
        ukurH.isi(batang(uH)); sudut.isi(memenuhi(okSudut)); linier.isi(memenuhi(okLinier)); kkh.isi(batang(persenKerangka(uH, okSudut, okLinier)));
        ukurV.isi(batang(uV)); tinggi.isi(memenuhi(okTinggi)); kkv.isi(batang(persenKerangka(uV, okTinggi)));
        selisih.isi(h("b", { text: s === null ? "—" : `${ribu(s)} mm` }));
        // tanda sama hanya diperingatkan bila tidak memenuhi: pada jalur tertutup, kesalahan penutup pergi dan pulang memang bisa bertanda sama (mis. 3 dan 5 mm)
        tanda.textContent = okTinggi === false && n.dh_pergi * n.dh_pulang > 0 ? "∆h pergi dan pulang bertanda sama. Arah pulang berlawanan, jadi tandanya seharusnya juga berlawanan; periksa dengan tombol ±." : "";
        // tiga angka di belakang koma (atau titik) hampir pasti meter atau pemisah ribuan, padahal kotaknya mm
        ["dh_pergi", "dh_pulang"].forEach((k) => { const meter = /[.,]\d{3}/.test(f[k].input.value); f[k].pesan(meter ? "Satuannya mm: 1,234 m ditulis 1234" : "", meter ? "warn" : ""); });
        return { n, salah };
      }
      f.titik_cabang.pesan("Isi 0 bila tidak ada"); f.dh_toleransi.pesan("D dalam km");
      el.addEventListener("input", hitung); hitung();
      return { el, baca: () => {
        const { n, salah } = hitung();
        if (kosong(n.titik_poligon)) { f.titik_poligon.salah(true); toast("Isi jumlah titik poligon.", "bad"); f.titik_poligon.input.focus(); return null; }
        if (salah) { toast("Periksa kotak yang berwarna merah.", "bad"); return null; }
        return { ...n, catatan: f.catatan.nilai() };
      } };
    }

    /** Peringatan (tidak menghalangi) bila angka kumulatif turun dibanding tanggal sebelumnya atau melewati tanggal sesudahnya. */
    function cekUrutan(isi, n, ctx) {
      if (kosong(n) || Number.isNaN(n)) return isi.pesan(ctx.sebelum ? `Catatan ${tglPendek(ctx.sebelum.tanggal)}: ${ribu(ctx.sebelum.titik)} titik` : "");
      if (ctx.sebelum && n < ctx.sebelum.titik) return isi.pesan(`Lebih kecil dari catatan ${tglPendek(ctx.sebelum.tanggal)} (${ribu(ctx.sebelum.titik)}). Isi jumlah seluruhnya, bukan tambahan hari itu.`, "warn");
      if (ctx.sesudah && n > ctx.sesudah.titik) return isi.pesan(`Lebih besar dari catatan ${tglPendek(ctx.sesudah.tanggal)} (${ribu(ctx.sesudah.titik)}).`, "warn");
      return isi.pesan(ctx.sebelum ? `+${ribu(n - ctx.sebelum.titik)} sejak ${tglPendek(ctx.sebelum.tanggal)}` : "");
    }
    function formDetil(v, ctx) {
      const f = { titik: isian("Jumlah titik detil sampai tanggal ini", v.titik, { bulat: true }), persen: isian("Perkiraan selesai", v.persen, { satuan: "%" }),
        poligon: isian("Titik poligon yang sudah dipakai", v.poligon, { bulat: true }), catatan: catatan("Catatan (opsional)", v.catatan) };
      const kr = ctx.d.kerangka[ctx.d.kerangka.length - 1], maks = kr ? kr.titik_poligon : null;
      const el = h("div", { class: "kk-form-isi form-grid" }, f.titik.el, f.persen.el, f.poligon.el, f.catatan.el);
      function hitung() {
        const n = { titik: f.titik.nilai(), persen: f.persen.nilai(), poligon: f.poligon.nilai() };
        const bad = { titik: Number.isNaN(n.titik) || n.titik < 0, persen: Number.isNaN(n.persen) || n.persen < 0 || n.persen > 100, poligon: Number.isNaN(n.poligon) || n.poligon < 0 || (maks !== null && n.poligon > maks) };
        Object.entries(bad).forEach(([k, b]) => f[k].salah(b));
        cekUrutan(f.titik, n.titik, ctx);
        f.persen.pesan(bad.persen ? "Antara 0 dan 100" : "Perkiraan luas yang sudah terukur", bad.persen ? "bad" : "");
        f.poligon.pesan(maks === null ? "" : `dari ${maks}`, bad.poligon ? "bad" : "");
        return { n, salah: Object.values(bad).some(Boolean) };
      }
      el.addEventListener("input", hitung); hitung();
      return { el, baca: () => {
        const { n, salah } = hitung();
        if (kosong(n.titik)) { f.titik.salah(true); toast("Isi jumlah titik detil.", "bad"); f.titik.input.focus(); return null; }
        if (salah) { toast("Periksa kotak yang berwarna merah.", "bad"); return null; }
        return { ...n, catatan: f.catatan.nilai() };
      } };
    }
    function formPlot(v, ctx) {
      const f = { titik: isian("Jumlah titik terplot sampai tanggal ini", v.titik, { bulat: true }), catatan: catatan("Catatan (opsional)", v.catatan) };
      const dt = ctx.d.detil[ctx.d.detil.length - 1], total = dt ? dt.titik : 0, hasil = barisHitung(total ? `Dari ${ribu(total)} titik detil` : "Jumlah titik detil belum dicatat");
      const el = h("div", { class: "kk-form-isi form-grid" }, h("div", null, f.titik.el), hasil.el, f.catatan.el);
      function hitung() {
        const n = f.titik.nilai(), salah = Number.isNaN(n) || n < 0;
        f.titik.salah(salah); cekUrutan(f.titik, n, ctx);
        if (total && n > total) f.titik.pesan(`Melebihi jumlah titik detil (${ribu(total)}). Periksa catatan detil terakhir.`, "warn");
        hasil.isi(batang(total && !kosong(n) && !salah ? Math.min(100, 100 * n / total) : null));
        return { n, salah };
      }
      el.addEventListener("input", hitung); hitung();
      return { el, baca: () => {
        const { n, salah } = hitung();
        if (kosong(n) || salah) { f.titik.salah(true); toast("Isi jumlah titik terplot dengan bilangan bulat.", "bad"); f.titik.input.focus(); return null; }
        return { titik: n, catatan: f.catatan.nilai() };
      } };
    }
    function formUji(v, ctx) {
      const kelas = [["", "—"], ["1", "Kelas 1"], ["2", "Kelas 2"], ["3", "Kelas 3"]];
      const f = {
        penguji_id: pilihan("Kelompok penguji", [["", "— pilih kelompok —"], ...ctx.d.kelompok_lain.map((k) => [k.id, `Kelompok ${k.no}` + (k.menguji ? ` (menguji Kel ${k.menguji})` : "")])], v.penguji_id),
        plan_titik: isian("Titik uji", v.plan_titik, { bulat: true }), plan_memenuhi: isian("Memenuhi", v.plan_memenuhi, { bulat: true }), plan_kelas: pilihan("Ketelitian", kelas, v.plan_kelas), plan_catatan: catatan("Catatan planimetris", v.plan_catatan),
        elev_kontur: isian("Garis kontur", v.elev_kontur, { bulat: true }), elev_titik: isian("Titik uji", v.elev_titik, { bulat: true }), elev_memenuhi: isian("Memenuhi", v.elev_memenuhi, { bulat: true }), elev_kelas: pilihan("Ketelitian", kelas, v.elev_kelas), elev_catatan: catatan("Catatan elevasi", v.elev_catatan),
        atribut_catatan: catatan("Toponim, legenda, informasi tepi, dan kelengkapan peta", v.atribut_catatan),
      };
      const plan = barisHitung("Titik yang memenuhi toleransi"), elev = barisHitung("Titik yang memenuhi toleransi");
      const el = h("div", { class: "kk-form-isi" }, h("div", { class: "form-grid" }, f.penguji_id.el),
        h("div", { class: "kk-form-dua" },
          kelompokIsian("Planimetris", h("div", { class: "form-grid rapat" }, f.plan_titik.el, f.plan_memenuhi.el, f.plan_kelas.el), plan.el, f.plan_catatan.el),
          kelompokIsian("Elevasi", h("div", { class: "form-grid rapat" }, f.elev_kontur.el, f.elev_titik.el, f.elev_memenuhi.el, f.elev_kelas.el), elev.el, f.elev_catatan.el)),
        kelompokIsian("Atribut", f.atribut_catatan.el));
      function hitung() {
        const n = Object.fromEntries(Object.entries(f).map(([k, x]) => [k, x.nilai()]));
        let salah = 0;
        ["plan_titik", "plan_memenuhi", "elev_kontur", "elev_titik", "elev_memenuhi"].forEach((k) => { const b = Number.isNaN(n[k]) || n[k] < 0 || (/_titik$/.test(k) && n[k] === 0); f[k].salah(b); if (b) salah++; });
        [["plan", plan], ["elev", elev]].forEach(([g, out]) => {
          const t = n[g + "_titik"], m = n[g + "_memenuhi"], lebih = !kosong(m) && m > (t || 0);
          f[g + "_memenuhi"].pesan(lebih ? "Melebihi jumlah titik uji" : "", "bad"); if (lebih) { f[g + "_memenuhi"].salah(true); salah++; }
          out.isi(batang(!lebih && t > 0 && !kosong(m) && !Number.isNaN(m) ? 100 * m / t : null));
        });
        return { n, salah };
      }
      el.addEventListener("input", hitung); hitung();
      return { el, baca: () => { const { n, salah } = hitung(); if (salah) { toast("Periksa kotak yang berwarna merah.", "bad"); return null; } return n; } };
    }

    /* ================================================================ SATU KELOMPOK */
    const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    async function viewKelompok(id, dariPeta) {
      memuat();
      const ambil = () => q(SP().rpc("kk_monitoring_kelompok", { p_kelompok_id: id }));
      let d = await ambil();
      const admin = sebagaiAdmin(d), aktif = d.anggota.filter((a) => !a.mundur);
      const semua = daftarTanggal(d.jadwal);
      const q0 = dariPeta ? "?dari=peta" : "";
      /** Tanggal yang boleh saya isi untuk pekerjaan Shift `kerja` (aturan yang sama dijaga server: private.kk_cek_isi). */
      const bolehTanggal = (kerja) => d.dikunci ? [] : semua.filter((t) => admin || (t.tgl <= d.hari_ini && t.shift.some((s) => s >= kerja && d.shift_saya.includes(s))));
      /** Tanggal awal formulir: hari ini bila boleh, atau tanggal terakhir yang sudah lewat, atau tanggal pertama (admin sebelum KK dimulai). */
      const tanggalAwal = (boleh) => (boleh.find((t) => t.tgl === d.hari_ini) || boleh.filter((t) => t.tgl < d.hari_ini).pop() || boleh[0]).tgl;
      const form = {};    // formulir yang sedang terbuka: kunci → { tanggal, kotor }
      const tandaiUbah = () => setUbah(Object.values(form).some((x) => x.kotor));
      setUbah(false);

      const KERJA = {
        kerangka: { shift: 1, judul: "Kerangka kontrol", form: formKerangka, isi: isiKerangka, nama: "kerangka kontrol" },
        detil: { shift: 2, judul: "Detil", form: formDetil, isi: isiDetil, nama: "detil" },
        plot: { shift: 3, judul: "Plotting", form: formPlot, isi: isiPlot, nama: "plotting" },
        uji: { shift: 3, judul: "Uji peta", form: formUji, isi: isiUji, nama: "uji peta" },
      };
      const wadah = Object.fromEntries([...Object.keys(KERJA), "presensi"].map((k) => [k, h("section", { class: "card kk-mon-kartu", dataset: { kerja: k } })]));

      const teksOleh = (x) => x.oleh || "—";
      /** Tombol Ubah/Hapus di riwayat, hanya untuk tanggal yang boleh saya isi. */
      function aksi(kunci, x) {
        if (!bolehTanggal(KERJA[kunci].shift).some((t) => t.tgl === x.tanggal)) return null;
        return h("div", { class: "kk-aksi" },
          h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Ubah", "aria-label": `Ubah catatan ${tglPendek(x.tanggal)}`, on: { click: () => bukaForm(kunci, x.tanggal) } }),
          h("button", { class: "btn btn-ghost btn-sm kk-hapus", type: "button", text: "Hapus", "aria-label": `Hapus catatan ${tglPendek(x.tanggal)}`, on: { click: () => hapus(kunci, x.tanggal) } }));
      }
      const kolomAksi = (kunci) => bolehTanggal(KERJA[kunci].shift).length > 0 && d[kunci].some((x) => aksi(kunci, x));
      function tabelRiwayat(kunci, kolom, baris) {
        const pakaiAksi = kolomAksi(kunci);
        return h("div", { class: "table-wrap" }, h("table", { class: "data kk-riwayat" },
          h("thead", null, h("tr", null, h("th", { text: "Tanggal" }), kolom.map((t) => h("th", { text: t })), h("th", { text: "Oleh" }), pakaiAksi ? h("th", { "aria-label": "Aksi" }) : null)),
          h("tbody", null, d[kunci].map((x, i) => h("tr", null,
            h("td", { class: "nowrap" }, h("b", { text: tglHari(x.tanggal) }), x.catatan ? h("div", { class: "muted small kk-cat", text: x.catatan }) : null),
            baris(x, d[kunci][i - 1]).map((c, n) => h("td", { class: "nowrap", "data-label": kolom[n] }, c)),
            h("td", { class: "nowrap muted", "data-label": "Oleh", text: teksOleh(x) }), pakaiAksi ? h("td", { class: "nowrap kk-sel-aksi" }, aksi(kunci, x)) : null)))));
      }

      function isiKerangka() {
        const x = d.kerangka[d.kerangka.length - 1];
        if (!x) return h("p", { class: "muted", text: "Belum ada catatan." });
        const baris = (nama, isi, ok) => h("div", { class: "kk-hasil" }, h("div", null, h("span", { class: "muted small", text: nama }), h("b", { text: isi })), ok === undefined ? null : memenuhi(ok));
        const ukur = (g) => `Titik poligon ${ribu(x[g + "_poligon"] ?? 0)}/${x.titik_poligon}` + (x.titik_cabang ? ` · cabang ${ribu(x[g + "_cabang"] ?? 0)}/${x.titik_cabang}` : " · tanpa titik cabang");
        const blok = (judul, p, g, ...hasil) => h("div", { class: "kk-blok" }, h("div", { class: "split" }, h("h3", { text: judul }), batang(p)), h("p", { class: "muted small", text: ukur(g) }), hasil);
        return [h("div", { class: "kk-form-dua" },
          blok("Horizontal (KKH)", x.persen_kkh, "kkh",
            baris("Sudut: fs terhadap toleransi", kosong(x.fs) ? "—" : `${ribu(x.fs)}″ / ${kosong(x.fs_toleransi) ? "—" : ribu(x.fs_toleransi) + "″"}`, x.fs_ok),
            baris("Linier: fl, minimal 1 : 10.000", kosong(x.fl) ? "—" : `1 : ${ribu(x.fl)}`, x.fl_ok)),
          blok("Vertikal (KKV)", x.persen_kkv, "kkv",
            baris("∆h pergi dan pulang", kosong(x.dh_pergi) && kosong(x.dh_pulang) ? "—" : `${ribu(x.dh_pergi)} mm dan ${ribu(x.dh_pulang)} mm`),
            baris("Selisih pergi + pulang, maksimal 12 mm √D", kosong(x.dh_selisih) ? "—" : `${ribu(x.dh_selisih)} mm / ${kosong(x.dh_toleransi) ? "—" : ribu(x.dh_toleransi) + " mm"}`, x.dh_ok))),
        h("p", { class: "muted small kk-bobot", text: "KKH: 50% titik terukur, 25% sudut, 25% linier. KKV: 50% titik terukur, 50% ∆h. Sudut, linier, dan ∆h ikut dihitung bila sudah memenuhi toleransi." }),
        h("details", { class: "kk-riwayat-buka", open: d.kerangka.length > 1 }, h("summary", { text: `Riwayat per tanggal (${d.kerangka.length})` }),
          tabelRiwayat("kerangka", ["KKH", "KKV", "fs", "fl", "Selisih ∆h"], (y) => [batang(y.persen_kkh), batang(y.persen_kkv),
            h("span", { class: "nowrap" }, kosong(y.fs) ? "—" : ribu(y.fs) + "″ ", kosong(y.fs) ? null : cek(y.fs_ok, y.fs_ok ? "✓" : kosong(y.fs_ok) ? "?" : "✗")),
            h("span", { class: "nowrap" }, kosong(y.fl) ? "—" : `1 : ${ribu(y.fl, 0)} `, kosong(y.fl) ? null : cek(y.fl_ok, y.fl_ok ? "✓" : "✗")),
            h("span", { class: "nowrap" }, kosong(y.dh_selisih) ? "—" : ribu(y.dh_selisih) + " mm ", kosong(y.dh_selisih) ? null : cek(y.dh_ok, y.dh_ok ? "✓" : kosong(y.dh_ok) ? "?" : "✗"))]))];
      }
      const tambahan = (x, dulu) => h("span", { class: "nowrap" }, h("b", { text: ribu(x.titik) }), dulu ? h("small", { class: "muted", text: ` ${x.titik >= dulu.titik ? "+" : "−"}${ribu(Math.abs(x.titik - dulu.titik))}` }) : null);
      function isiDetil() {
        if (!d.detil.length) return h("p", { class: "muted", text: "Belum ada catatan." });
        const kr = d.kerangka[d.kerangka.length - 1];
        return tabelRiwayat("detil", ["Titik detil", "Selesai", "Titik poligon dipakai"], (x, dulu) => [tambahan(x, dulu), batang(x.persen), kosong(x.poligon) ? "—" : `${x.poligon}${kr ? ` dari ${kr.titik_poligon}` : ""}`]);
      }
      function isiPlot() {
        if (!d.plot.length) return h("p", { class: "muted", text: "Belum ada catatan." });
        const dt = d.detil[d.detil.length - 1];
        return tabelRiwayat("plot", ["Titik terplot", dt ? `Dari ${ribu(dt.titik)} titik detil` : "Persen"], (x, dulu) => [tambahan(x, dulu), batang(x.persen)]);
      }
      function isiUji() {
        const u = d.uji;
        if (!u) return h("p", { class: "muted", text: "Belum ada hasil uji peta." });
        const uji = (d.kelompok_lain.find((k) => k.id === u.penguji_id) || {}).no;
        const blok = (judul, g, kontur) => h("div", { class: "kk-blok" }, h("div", { class: "split" }, h("h3", { text: judul }), batang(u[g + "_persen"])),
          h("p", { class: "muted small", text: [kosong(kontur) ? null : `${kontur} garis kontur`, kosong(u[g + "_titik"]) ? "Titik uji belum diisi" : `${ribu(u[g + "_memenuhi"])} dari ${u[g + "_titik"]} titik memenuhi`, u[g + "_kelas"] ? `Kelas ${u[g + "_kelas"]}` : null].filter(Boolean).join(" · ") }),
          u[g + "_catatan"] ? h("p", { class: "pre", text: u[g + "_catatan"] }) : null);
        return [h("p", { class: "muted small", style: { marginBottom: "10px" }, text: [tglHari(u.tanggal), uji ? `diuji Kelompok ${uji}` : "kelompok penguji belum diisi", `dicatat ${teksOleh(u)}`].join(" · ") }),
          h("div", { class: "kk-form-dua" }, blok("Planimetris", "plan"), blok("Elevasi", "elev", u.elev_kontur)),
          h("div", { class: "kk-blok" }, h("h3", { text: "Atribut" }), h("p", { class: "pre" + (u.atribut_catatan ? "" : " muted"), text: u.atribut_catatan || "Belum ada catatan." }))];
      }

      function gambar(kunci) {
        const c = KERJA[kunci], boleh = bolehTanggal(c.shift), ds = d.dosen[c.shift], buka = form[kunci];
        const hariIni = boleh.some((t) => t.tgl === d.hari_ini), adaHariIni = kunci === "uji" ? !!d.uji : d[kunci].some((x) => x.tanggal === d.hari_ini);
        const milikShift = admin || d.shift_saya.includes(c.shift);
        const label = kunci === "uji" ? (d.uji ? "Ubah hasil uji" : "+ Isi hasil uji") : !hariIni ? "+ Isi progres" : adaHariIni ? "Ubah catatan hari ini" : "+ Update hari ini";
        const bolehUji = kunci !== "uji" || !d.uji || boleh.some((t) => t.tgl === d.uji.tanggal);
        isiUlang(wadah[kunci],
          h("div", { class: "card-head" },
            h("div", null, h("p", { class: "eyebrow", text: `Shift ${c.shift}` }), h("h2", { text: c.judul }), h("p", { class: "muted small", text: ds ? `Pembimbing: ${ds.nama} (${ds.kode})` : "Dosen pembimbing belum diatur" })),
            boleh.length && bolehUji && !buka ? h("div", { class: "actions" },
              kunci === "uji" && d.uji ? h("button", { class: "btn btn-ghost btn-sm kk-hapus", type: "button", text: "Hapus", on: { click: () => hapus("uji") } }) : null,
              h("button", { class: "btn btn-sm " + (milikShift ? "btn-primary" : "btn-outline"), type: "button", text: label, on: { click: () => bukaForm(kunci) } })) : null),
          buka ? formulir(kunci, boleh) : null, c.isi());
      }
      function bukaForm(kunci, tanggal) {
        form[kunci] = { tanggal: tanggal || (kunci === "uji" && d.uji ? d.uji.tanggal : tanggalAwal(bolehTanggal(KERJA[kunci].shift))), kotor: false };
        tandaiUbah(); gambar(kunci);
        wadah[kunci].scrollIntoView({ block: "start" });
        const pertama = wadah[kunci].querySelector(".kk-form .kk-form-isi input, .kk-form .kk-form-isi select");
        if (pertama) pertama.focus({ preventScroll: true });
      }
      const tutupForm = (kunci) => { delete form[kunci]; tandaiUbah(); gambar(kunci); };

      function formulir(kunci, boleh) {
        const st = form[kunci], uji = kunci === "uji", daftar = uji ? (d.uji ? [d.uji] : []) : d[kunci];
        const isiForm = h("div"), ket = h("span", { class: "muted small" });
        let f;
        const sel = h("select", { class: "input", "aria-label": "Tanggal catatan", on: { change: () => { st.tanggal = sel.value; muatForm(!st.kotor); } } },
          boleh.map((t) => h("option", { value: t.tgl, selected: t.tgl === st.tanggal, text: `${tglHari(t.tgl)} · Shift ${gabung(t.shift)}${t.tgl === d.hari_ini ? " (hari ini)" : ""}${!uji && daftar.some((x) => x.tanggal === t.tgl) ? " · ada catatan" : ""}` })));
        /** Isi awal = catatan tanggal itu, atau salinan catatan terakhir sebelum tanggal itu (angka kumulatif biasanya hanya berubah sebagian). */
        function muatForm(isiBaru) {
          const ada = uji ? d.uji : daftar.find((x) => x.tanggal === st.tanggal), sebelum = uji ? null : daftar.filter((x) => x.tanggal < st.tanggal).pop(), sesudah = uji ? null : daftar.find((x) => x.tanggal > st.tanggal);
          ket.textContent = uji ? "" : ada ? "Menyimpan akan mengganti catatan tanggal ini." : isiBaru && sebelum ? `Angka awal disalin dari ${tglHari(sebelum.tanggal)}.` : "";
          const lama = isiBaru ? null : f.mentah();
          f = KERJA[kunci].form(ada || (sebelum ? { ...sebelum, catatan: null } : {}), { d, tanggal: st.tanggal, sebelum, sesudah });
          f.mentah = () => [...f.el.querySelectorAll("input, select, textarea")].map((el) => el.value);
          if (lama) { [...f.el.querySelectorAll("input, select, textarea")].forEach((el, i) => { el.value = lama[i]; }); f.el.dispatchEvent(new Event("input")); }
          isiUlang(isiForm, f.el);
        }
        muatForm(true);
        const btn = h("button", { class: "btn btn-primary", type: "submit", text: uji ? "Simpan hasil uji" : "Simpan progres" });
        return h("form", { class: "kk-form", noValidate: true, on: {
          input: (e) => { if (e.target !== sel && !st.kotor) { st.kotor = true; tandaiUbah(); } },
          submit: async (e) => {
            e.preventDefault();
            const data = f.baca();
            if (!data) return;
            btn.disabled = true;
            const rpc = uji ? ["kk_simpan_uji_peta", { p_kelompok_id: id, p_data: { ...data, tanggal: st.tanggal } }] : ["kk_simpan_progres", { p_kelompok_id: id, p_pekerjaan: kunci, p_tanggal: st.tanggal, p_data: data }];
            try { await q(SP().rpc(...rpc)); } catch (err) { btn.disabled = false; return toast(pesanError(err), "bad"); }
            await selesaiUbah(kunci, `Progres ${KERJA[kunci].nama} Kelompok ${d.no} tersimpan.`);
          } } },
          h("div", { class: "kk-form-tgl" }, h("div", { class: "field" }, h("label", { text: uji ? "Tanggal uji" : "Tanggal" }), sel), ket),
          isiForm,
          h("div", { class: "actions end" }, h("button", { class: "btn btn-outline", type: "button", text: "Batal", on: { click: () => tutupForm(kunci) } }), btn));
      }
      /** Setelah simpan/hapus: tutup formulir itu, ambil data terbaru, gambar ulang kartu lain yang tidak sedang diisi. */
      async function selesaiUbah(kunci, pesan) {
        delete form[kunci]; tandaiUbah();
        toast(pesan, "ok");
        try { d = await ambil(); } catch (e) { toast("Sudah tersimpan, tetapi tampilan belum diperbarui. Muat ulang halaman.", "bad"); }
        Object.keys(KERJA).forEach((k) => { if (!form[k]) gambar(k); });
        wadah[kunci].scrollIntoView({ block: "nearest" });
      }
      async function hapus(kunci, tanggal) {
        const ok = await dialog({ title: "Hapus catatan?", danger: true, ok: "Hapus", body: kunci === "uji" ? `Hasil uji peta Kelompok ${d.no} akan dihapus.` : `Catatan ${KERJA[kunci].nama} Kelompok ${d.no} tanggal ${tglPendek(tanggal)} akan dihapus.` });
        if (!ok) return;
        try {
          await q(kunci === "uji" ? SP().rpc("kk_simpan_uji_peta", { p_kelompok_id: id, p_data: null }) : SP().rpc("kk_hapus_progres", { p_kelompok_id: id, p_pekerjaan: kunci, p_tanggal: tanggal }));
        } catch (e) { return toast(pesanError(e), "bad"); }
        await selesaiUbah(kunci, "Catatan dihapus.");
      }

      function gambarPresensi() {
        isiUlang(wadah.presensi,
          h("div", { class: "card-head" }, h("h2", { text: "Anggota dan presensi" }), d.jadwal.length ? h("a", { class: "btn btn-outline btn-sm", href: M("/presensi"), text: "Buka presensi" }) : null),
          d.anggota.length ? tabelPresensi(d.anggota.map((a) => ({ ...a, kelompok_no: d.no })), d.jadwal, false) : h("p", { class: "muted", text: "Belum ada anggota." }), legendaStatus());
      }

      const urut = [...d.kelompok_lain, { id: d.id, no: d.no }].sort((a, b) => a.no - b.no), i = urut.findIndex((k) => k.id === d.id);
      const tetangga = (k, teks) => k ? h("a", { class: "btn btn-outline btn-sm", href: M(`/${k.id}${q0}`), text: teks.replace("#", k.no) }) : null;
      const jSaya = d.jadwal.filter((j) => d.shift_saya.includes(j.shift));
      const belumMulai = jSaya.length && jSaya.every((j) => j.mulai > d.hari_ini);
      const ket = d.dikunci ? h("div", { class: "notice info", text: "Periode ini sudah dikunci; progres hanya dapat dilihat." })
        : !d.jadwal.length ? tanpaJadwal({ id: d.periode_id, nama: d.periode }, admin, () => viewKelompok(id, dariPeta))
          : admin ? null
            : !d.shift_saya.length ? h("div", { class: "notice info", text: "Anda bukan dosen pembimbing kelompok ini, jadi progresnya hanya dapat dilihat." })
              : h("div", { class: "notice " + (belumMulai ? "info" : "ok"), text: `Anda membimbing kelompok ini di ${jSaya.map((j) => `Shift ${j.shift} (${rentang(j.mulai, j.selesai)})`).join(" dan ")}. ` + (belumMulai ? "Progres dapat diisi mulai tanggal itu." : "Progres dapat Anda isi untuk tanggal shift itu.") });
      tampil(kembali(dariPeta ? KR("/peta") : M(), dariPeta ? "Kembali ke Peta Lokasi" : "Kembali ke Monitoring Progress"),
        kepala("Kemah Kerja · Monitoring Progress", `Kelompok ${d.no}${d.lokasi ? " · Lokasi " + d.lokasi : ""}`, `${d.periode} · ${aktif.length} mahasiswa`,
          h("div", { class: "actions" }, admin ? h("span", { class: "mode-admin", text: "Mode admin" }) : null,
            d.lokasi_id ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Peta lokasi", on: { click: () => petaLokasiDialog(d.lokasi_id, `Kelompok ${d.no}`) } }) : null,
            tetangga(urut[i - 1], "‹ Kel #"), tetangga(urut[i + 1], "Kel # ›"))),
        ket, h("div", { class: "kk-mon-daftar" }, Object.values(wadah)));
      Object.keys(KERJA).forEach(gambar); gambarPresensi();
    }

    /* ================================================================ PRESENSI */
    const legendaStatus = () => h("div", { class: "kk-legenda kk-legenda-st" }, KODE.map((s) => h("span", null, selStatus(s), STATUS[s])), h("span", null, selStatus(""), "Belum diisi"));
    /** Mahasiswa × tanggal. Kolom ringkas di kanan hanya untuk rekap. */
    function tabelPresensi(anggota, jadwal, rekap) {
      const hari = daftarTanggal(jadwal), grup = perShift(hari);
      const awal = (t) => grup.some((g, i) => i && g.hari[0] === t) ? " awal" : "";   // garis batas antarshift
      const jumlah = (a, s) => Object.values(a.presensi).filter((v) => v === s).length;
      return h("div", { class: "table-wrap" }, h("table", { class: "data kk-ps-tabel" },
        h("thead", null,
          h("tr", null, rekap ? h("th", { rowSpan: 2, text: "Kel" }) : null, h("th", { rowSpan: 2, text: "Mahasiswa" }), grup.map((g) => h("th", { class: "kk-ps-shift", colSpan: g.hari.length, title: `Shift ${gabung(g.shift)}`, text: g.shift.length > 1 ? g.shift.join(" & ") : `Shift ${g.shift[0]}` })),
            rekap ? KODE.map((s) => h("th", { rowSpan: 2, class: "kk-ps-n", title: STATUS[s], text: s })) : null),
          h("tr", null, hari.map((t) => h("th", { class: "kk-ps-tgl" + awal(t), title: tglPanjang(t.tgl), text: tglPendek(t.tgl) })))),
        h("tbody", null, anggota.map((a) => h("tr", { class: a.mundur ? "mundur" : "" }, rekap ? h("td", { text: a.kelompok_no }) : null,
          h("td", { class: "kk-ps-nama" }, h("b", { text: a.nama }), h("small", { class: "muted", text: a.nim + (a.mundur ? " · mundur" : "") }), a.polut ? badgePolut() : null),
          hari.map((t) => h("td", { class: "kk-ps-sel" + awal(t) }, selStatus(a.presensi[t.tgl]))),
          rekap ? KODE.map((s) => h("td", { class: "kk-ps-n", text: jumlah(a, s) || "" })) : null)))));
    }

    let tertunda = 0;   // penyimpanan presensi yang belum selesai
    window.addEventListener("beforeunload", (e) => { if (tertunda) { e.preventDefault(); e.returnValue = ""; } });

    async function viewPresensi() {
      const x = await bukaPeriode("kk_presensi", viewPresensi);
      if (!x) return;
      const { d, aktif, admin, pilih } = x;
      const hari = daftarTanggal(d.jadwal), shiftDari = Object.fromEntries(hari.map((t) => [t.tgl, t.shift]));
      const s = stK("presensi", { tab: "isi", tanggal: null, buka: null, kelompok: "", cari: "", page: 1, size: 50 });
      if (s.periode !== aktif.id) Object.assign(s, { periode: aktif.id, tanggal: null, buka: null, kelompok: "", cari: "", page: 1 });
      if (!shiftDari[s.tanggal]) s.tanggal = hari.length ? (hari.find((t) => t.tgl === d.hari_ini) || hari.filter((t) => t.tgl < d.hari_ini).pop() || hari[0]).tgl : null;
      const kepalaIni = kepala("Kemah Kerja · Monitoring Progress", "Presensi", "Evaluasi malam, sekali per tanggal.", pilih);
      if (!hari.length || !d.kelompok.length) {
        return tampil(kepalaIni, navHalaman("/presensi"), !hari.length ? tanpaJadwal(aktif, admin, viewPresensi) : h("div", { class: "empty", text: "Belum ada anggota kelompok pada periode ini." }));
      }
      const semuaAktif = d.kelompok.flatMap((k) => k.anggota.filter((a) => !a.mundur));
      const boleh = (t) => !d.dikunci && (admin || (t <= d.hari_ini && shiftDari[t].some((x) => d.shift_saya.includes(x))));
      const isi = h("div");

      /* ---- simpan: tampilan berubah dulu, penyimpanan antre satu per satu */
      let antre = Promise.resolve(), adaGagal = false;
      function simpan(perubahan) {   // { mahasiswa_id: "H" | … | null }
        const t = s.tanggal;
        semuaAktif.forEach((a) => { if (a.id in perubahan) { if (perubahan[a.id]) a.presensi[t] = perubahan[a.id]; else delete a.presensi[t]; } });
        gambarIsi(); tertunda++;
        antre = antre.then(async () => {
          let hasil = null;
          try { hasil = await q(SP().rpc("kk_simpan_presensi", { p_periode_id: aktif.id, p_tanggal: t, p_data: perubahan })); }
          catch (e) { adaGagal = true; toast(`Presensi belum tersimpan: ${pesanError(e)}`, "bad"); }
          if (--tertunda) return;
          // antrean kosong → samakan dengan server (termasuk isian dosen lain); bila ada yang gagal, ambil ulang semuanya
          if (adaGagal) {
            try {
              const m = Object.fromEntries((await q(SP().rpc("kk_presensi", { p_periode_id: aktif.id }))).kelompok.flatMap((k) => k.anggota).map((a) => [a.id, a.presensi]));
              if (tertunda) return;
              semuaAktif.forEach((a) => { a.presensi = m[a.id] || {}; });
              adaGagal = false;
            } catch (_) { return; }   // masih luring: tampilan terakhir dipertahankan
          } else semuaAktif.forEach((a) => { if (hasil[a.id]) a.presensi[t] = hasil[a.id]; else delete a.presensi[t]; });
          if (isi.isConnected && s.tab === "isi") gambarIsi();
        });
      }
      const hadirkan = (anggota) => simpan(Object.fromEntries(anggota.filter((a) => !a.presensi[s.tanggal]).map((a) => [a.id, "H"])));

      function barisKelompok(k) {
        const t = s.tanggal, ang = k.anggota.filter((a) => !a.mundur), isiN = ang.filter((a) => a.presensi[t]).length, bisa = boleh(t), buka = s.buka === k.id;
        const tepat = ang.filter((a) => a.presensi[t] === "H").length;
        const lain = KODE.slice(1).map((c) => [c, ang.filter((a) => a.presensi[t] === c).map((a) => a.nama)]).filter(([, n]) => n.length);
        const idIsi = "ps-" + k.id;
        return h("article", { class: "kk-ps-kel" + (isiN === ang.length ? " lengkap" : isiN ? " sebagian" : "") + (buka ? " buka" : ""), dataset: { kelompok: k.no } },
          h("div", { class: "kk-ps-kepala" },
            h("div", { class: "kk-ps-judul" }, h("b", { text: `Kel ${k.no}` }), h("span", { class: "muted small", text: isiN && isiN < ang.length ? `${isiN} dari ${ang.length} terisi` : `${ang.length} mahasiswa` })),
            h("div", { class: "kk-ps-ringkas" }, tepat ? h("span", { class: "badge ok", text: `${tepat} hadir` }) : null, lain.map(([c, n]) => h("span", { class: "badge st-" + c, text: `${STATUS[c]}: ${n.join(", ")}` }))),
            h("div", { class: "actions" },
              bisa && isiN < ang.length ? h("button", { class: "btn btn-sm btn-primary", type: "button", text: isiN ? `Hadir sisanya (${ang.length - isiN})` : `Hadir semua (${ang.length})`, "aria-label": `Tandai hadir ${ang.length - isiN} mahasiswa kelompok ${k.no}`, dataset: { f: "h" + k.id }, on: { click: () => hadirkan(ang) } }) : null,
              h("button", { class: "btn btn-sm btn-outline", type: "button", "aria-expanded": String(buka), "aria-controls": idIsi, "aria-label": `${bisa ? "Tandai" : "Rincian"} kelompok ${k.no}`, dataset: { f: "b" + k.id }, text: buka ? "Tutup" : bisa ? "Tandai" : "Rincian", on: { click: () => { s.buka = buka ? null : k.id; gambarIsi(); } } }))),
          buka ? h("div", { class: "kk-ps-isi", id: idIsi }, ang.map((a) => h("div", { class: "kk-ps-mhs" },
            h("div", null, h("b", { text: a.nama }), h("small", { class: "muted", text: a.nim }), a.polut ? badgePolut() : null),
            bisa ? h("div", { class: "kk-ps-pilih", role: "group", "aria-label": `Presensi ${a.nama}` }, KODE.map((c) => h("button", { type: "button", class: "st-" + c + (a.presensi[t] === c ? " on" : ""), "aria-pressed": String(a.presensi[t] === c), title: STATUS[c], "aria-label": STATUS[c], dataset: { f: a.id + c },
              on: { click: () => { if (a.presensi[t] !== c) simpan({ [a.id]: c }); } } }, h("span", { class: "hrf", text: c }), h("span", { class: "kata", text: c === "A" ? "Alpa" : STATUS[c] })))) : selStatus(a.presensi[t]))),
            bisa ? h("p", { class: "muted small kk-ps-ket", text: "H hadir, T terlambat, S sakit, I izin, A tanpa keterangan" }) : null,
            bisa && isiN ? h("button", { class: "btn btn-ghost btn-sm kk-hapus", type: "button", text: `Kosongkan presensi Kel ${k.no} tanggal ini`, on: { click: () => simpan(Object.fromEntries(ang.map((a) => [a.id, null]))) } }) : null) : null);
      }
      function gambarIsi() {
        const t = s.tanggal, i = hari.findIndex((v) => v.tgl === t), bisa = boleh(t), sisa = semuaAktif.filter((a) => !a.presensi[t]).length;
        const fokus = isi.contains(document.activeElement) ? document.activeElement.dataset.f : null;
        const pilihTgl = perShift(hari).map((g) => h("div", { class: "kk-hari-shift" }, h("span", { class: "muted small", text: `Shift ${g.shift.join(" & ")}` }), h("div", null, g.hari.map((v) => {
          const n = semuaAktif.filter((a) => a.presensi[v.tgl]).length, nanti = v.tgl > d.hari_ini && !admin;
          return h("button", { type: "button", class: (v.tgl === t ? "active " : "") + (n === semuaAktif.length ? "penuh" : n ? "sebagian" : ""), disabled: nanti, "aria-pressed": String(v.tgl === t), "aria-label": tglPanjang(v.tgl), dataset: { f: v.tgl },
            title: nanti ? "Belum berlangsung" : `${n} dari ${semuaAktif.length} terisi`, on: { click: () => { s.tanggal = v.tgl; s.buka = null; gambarIsi(); } } },
          h("small", { text: HARI[urai(v.tgl).w] }), h("b", { text: tglPendek(v.tgl) }), h("i"));
        }))));
        isiUlang(isi, h("div", { class: "kk-hari" }, pilihTgl),
          h("div", { class: "split kk-ps-bar" },
            h("div", null, h("h2", { text: tglPanjang(t) }), h("p", { class: "muted small", text: `Shift ${gabung(shiftDari[t])}, hari ke-${i + 1}${t === d.hari_ini ? " (hari ini)" : ""} · ${semuaAktif.length - sisa} dari ${semuaAktif.length} mahasiswa terisi` })),
            bisa && sisa ? h("button", { class: "btn btn-outline", type: "button", text: sisa === semuaAktif.length ? "Hadir semua kelompok" : `Hadir semua yang tersisa (${sisa})`, on: { click: () => hadirkan(semuaAktif) } }) : null),
          bisa ? null : h("div", { class: "notice info", text: d.dikunci ? "Periode ini sudah dikunci; presensi hanya dapat dilihat." : t > d.hari_ini ? "Tanggal ini belum berlangsung." : `Presensi tanggal ini diisi dosen pembimbing Shift ${gabung(shiftDari[t])} atau admin Kemah Kerja.` }),
          h("div", { class: "kk-ps-daftar" }, d.kelompok.map(barisKelompok)));
        // tombol yang tadi dipakai digambar ulang (atau hilang, mis. "Hadir semua" setelah lengkap) → fokus jangan terlempar ke awal halaman
        if (fokus) { const el = isi.querySelector(`[data-f="${fokus}"]`) || isi.querySelector(`[data-f="b${fokus.slice(1)}"]`); if (el) el.focus({ preventScroll: true }); }
      }

      function gambarRekap() {
        const semua = d.kelompok.flatMap((k) => k.anggota.map((a) => ({ ...a, kelompok_no: k.no, lokasi: k.lokasi })));
        const tabel = h("div"), kaki = h("div");
        function isiTabel() {
          const c = s.cari.trim().toLowerCase();
          const rows = semua.filter((a) => (!s.kelompok || String(a.kelompok_no) === s.kelompok) && (!c || `${a.nama} ${a.nim}`.toLowerCase().includes(c)));
          isiUlang(tabel, rows.length ? tabelPresensi(potong(rows, s), d.jadwal, true) : h("div", { class: "empty", text: "Tidak ada mahasiswa yang cocok." }));
          isiUlang(kaki, rows.length > 25 ? pager(rows.length, s, isiTabel, [25, 50, 200]) : null);
        }
        const ulang = () => { s.page = 1; isiTabel(); };
        isiUlang(isi, h("div", { class: "toolbar" },
          h("select", { class: "input", "aria-label": "Kelompok", on: { change: (e) => { s.kelompok = e.target.value; ulang(); } } }, h("option", { value: "", text: "Semua kelompok" }), d.kelompok.map((k) => h("option", { value: k.no, text: `Kelompok ${k.no}`, selected: s.kelompok === String(k.no) }))),
          h("input", { class: "input grow", type: "search", placeholder: "Cari nama atau NIM…", value: s.cari, "aria-label": "Cari mahasiswa", on: { input: (e) => { s.cari = e.target.value; ulang(); } } }),
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Unduh CSV", on: { click: () => unduhCsv(`Presensi Kemah Kerja ${aktif.kode.replace("/", "-")}.csv`,
            ["Kelompok", "Lokasi", "NIM", "Nama", ...hari.map((t) => `Shift ${t.shift.join("/")} ${t.tgl}`), ...KODE.map((c) => STATUS[c])],
            semua.map((a) => [a.kelompok_no, a.lokasi, a.nim, a.nama, ...hari.map((t) => a.presensi[t.tgl] || ""), ...KODE.map((c) => Object.values(a.presensi).filter((v) => v === c).length)])) } })),
        legendaStatus(), tabel, kaki);
        isiTabel();
      }
      const tab = h("div", { class: "eks-seg kk-ps-tab", role: "group", "aria-label": "Tampilan presensi" }, [["isi", "Per tanggal"], ["rekap", "Rekap"]].map(([v, t]) => h("button", { type: "button", dataset: { v }, text: t, on: { click: () => bukaTab(v) } })));
      function bukaTab(v) {
        s.tab = v;
        [...tab.children].forEach((b) => { const on = b.dataset.v === v; b.classList.toggle("active", on); b.setAttribute("aria-pressed", String(on)); });
        if (v === "isi") gambarIsi(); else gambarRekap();
      }
      tampil(kepalaIni, h("div", { class: "split kk-ps-nav" }, navHalaman("/presensi"), tab), isi);
      bukaTab(s.tab);
    }

    /* ================================================================ dipakai Peta Lokasi, Admin, dan router KK */
    /** Progres ringkas kelompok di Peta Lokasi. p = { s1, s2, s3, uji } dari RPC kk_peta. */
    function progresPeta(kelompok, ringkas) {
      if (!kelompok.progres) return h("span", { class: "muted", text: "—" });   // server belum mengirim progres (migrasi monitoring belum dijalankan)
      const p = kelompok.progres, href = M(`/${kelompok.id}?dari=peta`);
      const teks = [1, 2, 3].map((n) => `Shift ${n} ${kosong(p["s" + n]) ? "belum ada" : persen(p["s" + n])}`).join(", ");
      if (ringkas) {
        return h("a", { class: "kk-p3", href, title: `${teks}. Buka progres kelompok ${kelompok.no}`, "aria-label": `Progres kelompok ${kelompok.no}: ${teks}. Buka rincian`, on: { click: (e) => e.stopPropagation() } },
          [1, 2, 3].map((n) => h("i", null, h("span", { style: { width: `${Math.min(100, Number(p["s" + n]) || 0)}%` } }))));
      }
      return h("div", { class: "kk-p3-popup" }, [1, 2, 3].map((n) => h("div", null, h("span", { text: `Shift ${n}` }), batang(p["s" + n]))), h("a", { href, text: "Lihat progres kelompok" }));
    }
    async function route(s, params) {
      if (!kk.bolehPeta()) {
        return halamanError("Belum ada akses Monitoring Progress", "Monitoring Progress hanya untuk dosen serta admin dan pemantau Kemah Kerja.", h("a", { class: "btn btn-primary", href: "#/", text: "Ke beranda SIPINTAS" }));
      }
      if (!s.length) return viewRingkasan();
      if (s[0] === "presensi") return viewPresensi();
      if (UUID.test(s[0])) return viewKelompok(s[0], !!params && params.get("dari") === "peta");
      return halamanError("Halaman tidak ditemukan", "Alamat yang Anda buka tidak tersedia.", h("a", { class: "btn btn-primary", href: M(), text: "Ke Monitoring Progress" }));
    }
    return { route, progresPeta, aturJadwal, ambilJadwal, teksJadwal };
  };
})();
