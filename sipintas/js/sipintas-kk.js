/* ==========================================================================
   SIPINTAS v2 — Modul Kemah Kerja (Supabase)
   --------------------------------------------------------------------------
   * Dipanggil oleh sipintas.js (rute #/kk…) dengan objek bantu `api`
     (h, toast, dialog, tampil, pager, q, SP, flag peran, …).
   * Penilaian per KELOMPOK: satu formulir = satu kelompok × satu komponen
     (tes awal, ujian praktik, shift 1–3, studio), skor 0–100 per mahasiswa per butir.
   * Tim polut (tim poligon utama, satu utusan per kelompok) dinilai satu dosen untuk semua kelompok lewat
     #/kk/polut/<periode>?komp=…: di Shift 1 terpisah dari kelompoknya; di Studio opsional, dan nilainya
     dirata-rata dengan nilai dosen kelompok. Di komponen lain ia dinilai bersama kelompoknya.
   * Peta Lokasi (#/kk/peta) hanya-baca untuk seluruh dosen, lewat RPC sipintas.kk_peta.
   * Monitoring Progress & presensi (#/kk/monitoring…) ada di sipintas-kk-monitoring.js.
   * Nilai hanya dikirim lewat RPC sipintas.kk_kirim_nilai / kk_kirim_polut; impor kelompok &
     nilai admin lewat RPC kk_impor_kelompok / kk_impor_nilai (pratinjau dulu).
   * Keamanan sesungguhnya ada di database (RLS + RPC); menu hanya tampilan.
   * DOM dibangun dengan textContent (tanpa innerHTML untuk data).
   ========================================================================== */
(function () {
  "use strict";
  /** Tanggal "YYYY-MM-DD" menurut jam perangkat (WIB), bukan UTC: toISOString() mundur sehari sebelum 07.00 WIB. */
  const tglLokal = (ms = Date.now()) => { const d = new Date(ms); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`; };

  window.SipintasKK = function buatModulKK(api) {
    const { h, $, $$, toast, dialog, pesanError, tampil, memuat, halamanError, kepala, kembali, pager, potong, f2, bulat2, tgl, q, SP } = api;
    const KR = (p = "") => "#/kk" + p;
    const F = () => api.flags();              // { isAdmin, isPantau, isDosen, lvl, me }
    const KOMP_SINGKAT = { elok: "Tes Awal", pretest: "Ujian Praktik", shift1: "Shift 1", shift2: "Shift 2", shift3: "Shift 3", studio: "Studio" };
    const singkat = (k) => KOMP_SINGKAT[k.kode || k] || (k.nama || k);
    const STATUS = { belum: ["Belum dinilai", "bad"], draf: ["Draf tersimpan", "warn"], final: ["Nilai terkirim", "ok"] };
    const STATUS_PERIODE = { persiapan: "Persiapan", berjalan: "Berjalan", selesai: "Selesai" };
    const LEVEL = ["Sangat baik · 80–100", "Baik · 70–79", "Cukup · 60–69", "Kurang · < 60"];
    const state = {};
    /** replaceChildren tanpa menulis "null" untuk anak bersyarat. */
    const isiUlang = (el, ...n) => el.replaceChildren(...n.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));
    const stK = (nama, awal) => (state[nama] ||= (typeof awal === "function" ? awal() : { ...awal }));
    let dirty = false;
    window.addEventListener("beforeunload", (e) => { if (dirty) { e.preventDefault(); e.returnValue = ""; } });

    /* ------------------------------------------------------------ data bersama */
    let periodeCache = null;
    async function daftarPeriode(segarkan = false) {
      if (!periodeCache || segarkan) {
        periodeCache = await q(SP().from("kk_periode").select("id,kode,nama,status,dikunci,semester,tanggal_mulai,tanggal_selesai,catatan,sumber,lokasi_set_id").order("kode", { ascending: false }));
      }
      return periodeCache;
    }
    function periodeAktif(list) {
      let id = null;
      try { id = sessionStorage.getItem("sipintas.kk.periode"); } catch (_) { /* abaikan */ }
      return list.find((p) => p.id === id) || list.find((p) => p.status === "berjalan") || list[0] || null;
    }
    function simpanPeriode(id, kunci = "sipintas.kk.periode") { try { sessionStorage.setItem(kunci, id); } catch (_) { /* abaikan */ } }
    /** Periode default "Penilaian Saya": pilihan dosen di halaman ini (bila masih ada), lalu periode
     *  terbaru yang masih punya tugas terbuka, lalu periode terbaru yang punya kartu.
     *  Sengaja tidak memakai pilihan periode di halaman admin/rekap, agar periode baru langsung tampil. */
    const KUNCI_SAYA = "sipintas.kk.periode.saya";
    function periodeSaya(adaKartu, kartu) {
      let id = null;
      try { id = sessionStorage.getItem(KUNCI_SAYA); } catch (_) { /* abaikan */ }
      return adaKartu.find((p) => p.id === id)
        || adaKartu.find((p) => kartu.some((k) => k.periode_id === p.id && perluDinilai(k)))
        || adaKartu[0] || null;
    }
    /** Kartu yang masih menunggu nilai dosen: komponen dibuka, belum final, periode tidak dikunci. */
    const perluDinilai = (k) => k.dibuka && k.status !== "final" && !k.periode_dikunci;
    function pilihPeriode(list, aktif, onChange, kunci) {
      return h("select", { class: "input", "aria-label": "Periode Kemah Kerja", style: { width: "auto", minWidth: "220px" },
        on: { change: (e) => { simpanPeriode(e.target.value, kunci); onChange(); } } },
        list.map((p) => h("option", { value: p.id, selected: aktif && p.id === aktif.id,
          text: `${p.nama}${p.dikunci ? " · dikunci" : p.status === "berjalan" ? " · berjalan" : ""}` })));
    }
    async function komponenPeriode(periodeId) {
      return q(SP().from("v_kk_komponen").select("*").eq("periode_id", periodeId).order("urutan"));
    }
    const badgeStatus = (s) => h("span", { class: "badge " + STATUS[s][1], text: STATUS[s][0] });

    /* ---- tim polut (tim poligon utama): utusan tiap kelompok yang di Shift 1 bekerja, dan dinilai, terpisah dari kelompoknya */
    const adalahPolut = (a) => !!a.polut && a.status === "aktif";
    const badgePolut = () => h("span", { class: "badge polut", title: "Tim poligon utama: utusan kelompok di Shift 1", text: "Tim polut" });
    /** Komponen yang dapat punya penilai tim polut (satu dosen untuk semua kelompok): true = harus ditentukan, false = opsional. */
    const PENILAI_POLUT = { shift1: true, studio: false };
    const polutTerpisah = (penilai) => { const t = "Tim polut dinilai terpisah " + (penilai ? "oleh " + penilai : "(penilainya belum ditentukan admin)"); return t.endsWith(".") ? t : t + "."; };
    const polutDirata = (penilai) => `Tim polut juga dinilai oleh ${penilai}; nilai Studio-nya adalah rata-rata kedua penilai.`;
    /** Baris penilaian tim polut satu periode, diringkas per komponen: { shift1: { penilai_id, …, orang, terkirim, terisi, skor, status } }. */
    function ringkasPolut(penilaian) {
      const out = {};
      penilaian.filter((p) => p.polut && p.jumlah_anggota).forEach((p) => {   // baris kelompok yang tidak lagi punya tim polut dilewati
        const x = (out[p.komponen_kode] ||= { penilai_id: p.penilai_id, penilai_nama: p.penilai_nama, penilai_kode: p.penilai_kode, orang: 0, terkirim: 0, terisi: 0, skor: 0 });
        x.orang++; x.terkirim += p.status === "final" ? 1 : 0; x.terisi += p.jumlah_terisi; x.skor += p.jumlah_butir;
      });
      Object.values(out).forEach((x) => { x.status = x.terkirim === x.orang ? "final" : x.terisi ? "draf" : "belum"; });
      return out;
    }
    const kemajuanPolut = (x) => x.terkirim ? `${x.terkirim} dari ${x.orang} orang terkirim` : `${x.terisi}/${x.skor} skor`;
    const BAGIAN = 5;   // orang per halaman formulir tim polut, seukuran satu kelompok
    /** Nomor kelompok yang ringkas: "1–5" bila berurutan, selain itu "2, 5, 9". */
    const rentang = (no) => no.length > 2 && no[no.length - 1] - no[0] === no.length - 1 ? `${no[0]}–${no[no.length - 1]}` : no.join(", ");
    function bagiPolut(orang) {
      const out = [];
      for (let i = 0; i < orang.length; i += BAGIAN) { const isi = orang.slice(i, i + BAGIAN); out.push({ isi, label: rentang(isi.map((x) => x.kelompok_no)) }); }
      return out;
    }
    /** no = nomor kelompok yang bagiannya dibuka; tanpa nomor: bagian pertama yang belum selesai. */
    const tautanPolut = (periodeId, kode, no, semua) => KR(`/polut/${periodeId}?komp=${kode}${no ? "&kel=" + no : ""}${semua ? "&semua=1" : ""}`);
    /** Pilihan bagian tim polut beserta kemajuannya; x = { kelompok_no, terisi, final }. */
    function daftarBagian(bagian, jumlahButir, tautan, aktif = null) {
      return h("nav", { class: "kk-bagian no-print", "aria-label": "Bagian tim polut" }, bagian.map((b) => {
        const terisi = b.isi.reduce((n, x) => n + x.terisi, 0), kirim = b.isi.filter((x) => x.final).length;
        const st = kirim === b.isi.length ? "final" : terisi ? "draf" : "belum";
        return h("a", { href: tautan(b), class: "s-" + st + (b === aktif ? " active" : ""), "aria-current": b === aktif ? "page" : null },
          h("b", { text: "Kelompok " + b.label }),
          h("small", { text: st === "final" ? "Nilai terkirim" : kirim ? `${kirim} dari ${b.isi.length} orang terkirim` : st === "draf" ? `${terisi} dari ${b.isi.length * jumlahButir} skor` : "Belum dinilai" }));
      }));
    }
    function unduhCsv(nama, head, rows) {
      const esc = (v) => `"${String(v ?? "").replace(/"/g, '""')}"`;
      const lines = [head.map(esc).join(",")].concat(rows.map((r) => r.map(esc).join(",")));
      const blob = new Blob(["﻿" + lines.join("\r\n")], { type: "text/csv;charset=utf-8" });
      const a = h("a", { href: URL.createObjectURL(blob), download: nama });
      document.body.append(a); a.click(); a.remove();
    }

    /* ================================================================ PENILAIAN SAYA */
    async function viewBeranda() {
      const { isDosen, isAdmin, isPantau } = F();
      if (!isDosen) {
        if (isAdmin) return (location.hash = KR("/admin"));
        if (isPantau) return (location.hash = KR("/rekap"));
        return halamanError("Belum ada akses Kemah Kerja", "Akun Anda tidak memiliki peran penilai, admin, atau pemantau Kemah Kerja.",
          h("a", { class: "btn btn-primary", href: "#/", text: "Ke beranda SIPINTAS" }));
      }
      memuat();
      let [periode, kartu] = await Promise.all([daftarPeriode(), q(SP().from("v_kk_kartu").select("*"))]);
      // periode baru dibuat setelah daftar periode di-cache → muat ulang daftar
      if (kartu.some((k) => !periode.some((p) => p.id === k.periode_id))) periode = await daftarPeriode(true);
      // periode yang punya kartu saya (urut terbaru); default: periode terbaru yang masih punya tugas
      const adaKartu = periode.filter((p) => kartu.some((k) => k.periode_id === p.id));
      const aktif = adaKartu.length ? periodeSaya(adaKartu, kartu) : periodeAktif(periode);
      const rows = kartu.filter((k) => aktif && k.periode_id === aktif.id)
        .sort((a, b) => a.komponen_urutan - b.komponen_urutan || a.kelompok_no - b.kelompok_no);
      const s = stK("beranda", { tab: "", page: 1, size: 9 });
      const komp = [];
      rows.forEach((r) => {
        const k = komp.find((x) => x.kode === r.komponen_kode);
        if (!k) komp.push({ kode: r.komponen_kode, nama: r.komponen_nama, urutan: r.komponen_urutan });
        else if (!r.polut) k.nama = r.komponen_nama;
      });
      const perlu = rows.filter(perluDinilai);
      const kelompok = rows.filter((r) => !r.polut), polut = rows.find((r) => r.polut), perluPolut = perlu.find((r) => r.polut), nPerluKel = perlu.filter((r) => !r.polut).length;
      const tertutup = rows.filter((r) => !r.dibuka && r.status !== "final" && !r.periode_dikunci);
      if (s.periode !== (aktif && aktif.id)) { s.periode = aktif && aktif.id; s.tab = ""; s.page = 1; }
      if (!komp.find((k) => k.kode === s.tab)) {
        s.tab = (komp.find((k) => perlu.some((r) => r.komponen_kode === k.kode))
          || komp.find((k) => rows.some((r) => r.komponen_kode === k.kode && r.dibuka)) || komp[0] || {}).kode || "";
      }

      const head = kepala("Kemah Kerja · Penilaian Saya", "Penilaian Kemah Kerja",
        !rows.length ? "Belum ada kelompok yang ditugaskan kepada Anda pada periode ini."
          : perlu.length ? `Ada ${[nPerluKel ? `${nPerluKel} kelompok` : "", perluPolut ? `tim polut (${perluPolut.jumlah_anggota} mahasiswa)` : ""].filter(Boolean).join(" dan ")} yang menunggu penilaian Anda.`
          : tertutup.length ? "Kelompok sudah ditugaskan kepada Anda, tetapi penilaiannya belum dibuka oleh admin Kemah Kerja."
          : "Semua penilaian Anda sudah terkirim. Terima kasih!",
        adaKartu.length > 1 ? pilihPeriode(adaKartu, aktif, viewBeranda, KUNCI_SAYA) : (aktif ? h("span", { class: "badge dim", text: aktif.nama }) : null));
      const hitung = (st) => rows.filter((r) => r.status === st).length;
      const stats = h("div", { class: "stats" },
        h("div", { class: "stat warn" }, h("b", { text: hitung("belum") }), h("span", { text: "Belum dinilai" })),
        h("div", { class: "stat" }, h("b", { text: hitung("draf") }), h("span", { text: "Draf tersimpan" })),
        h("div", { class: "stat" }, h("b", { text: hitung("final") }), h("span", { text: "Nilai terkirim" })),
        kelompok.length || !polut ? h("div", { class: "stat" }, h("b", { text: new Set(kelompok.map((r) => r.kelompok_id)).size }), h("span", { text: "Kelompok" })) : null,
        polut ? h("div", { class: "stat" }, h("b", { text: polut.jumlah_anggota }), h("span", { text: "Mahasiswa tim polut" })) : null);
      const isi = h("div");
      const tabs = h("div", { class: "tabs", role: "tablist" }, komp.map((k) => {
        const n = rows.filter((r) => r.komponen_kode === k.kode).length;
        const nPerlu = perlu.filter((r) => r.komponen_kode === k.kode).length;
        return h("button", { type: "button", role: "tab", class: s.tab === k.kode ? "active" : "", "aria-selected": String(s.tab === k.kode),
          on: { click: () => { s.tab = k.kode; s.page = 1; $$(".tabs button").forEach((b) => { const on = b.dataset.k === k.kode; b.classList.toggle("active", on); b.setAttribute("aria-selected", String(on)); }); isiTab(); } },
          dataset: { k: k.kode } }, h("span", { class: "tab-panjang", text: k.nama }), h("span", { class: "tab-pendek", text: singkat(k.kode) }), h("span", { class: "count" + (nPerlu ? " warn" : ""), text: nPerlu ? `${nPerlu}/${n}` : n }));
      }));
      function isiTab() {
        const list = rows.filter((r) => r.komponen_kode === s.tab);
        if (!list.length) return isiUlang(isi, h("div", { class: "empty", text: "Tidak ada kelompok yang ditugaskan kepada Anda." }));
        const biasa = list.filter((r) => !r.polut);
        isiUlang(isi, list.filter((r) => r.polut).map(kartuPolut),
          biasa.length ? h("div", { class: "grid grid-2" }, potong(biasa, s).map(kartuKelompok)) : null,
          biasa.length > s.size ? pager(biasa.length, s, isiTab, [9, 18, 36]) : null);
      }
      const { isAdmin: adm, isPantau: pan } = F();
      const lain = (adm || pan) ? h("p", { class: "muted small", style: { marginTop: "18px" } }, "Anda juga dapat membuka ",
        pan ? h("a", { href: KR("/rekap"), text: "rekap nilai" }) : null, pan && adm ? " dan " : "",
        adm ? h("a", { href: KR("/admin"), text: "halaman admin Kemah Kerja" }) : null, ".") : null;
      tampil(head, aktif && aktif.dikunci ? h("div", { class: "notice info", text: "Periode ini sudah dikunci; nilai hanya dapat dilihat." }) : null,
        stats, komp.length ? tabs : null, isi, lain);
      if (komp.length) isiTab(); else isiUlang(isi, h("div", { class: "empty", text: "Belum ada kelompok yang ditugaskan kepada Anda." }));
    }

    const KELAS_KARTU = { belum: "todo", draf: "draft", final: "done" };
    const teksBuka = (r, terkunci, belumDibuka) => terkunci ? "Lihat nilai" : belumDibuka ? "Lihat rubrik" : r.status === "belum" ? "Lakukan penilaian" : "Lanjutkan draf";
    const barSkor = (r, total) => h("span", { class: "kk-bar", title: `${r.jumlah_terisi} dari ${total} skor terisi` },
      h("i", { style: { width: (total ? Math.round(100 * r.jumlah_terisi / total) : 0) + "%" } }), h("span", { text: `${r.jumlah_terisi}/${total} skor` }));

    /** Satu kartu untuk seluruh tim polut yang dinilai dosen ini, dibuka per lima orang. */
    function kartuPolut(r) {
      const orang = r.anggota || [], bagian = bagiPolut(orang), terkunci = r.periode_dikunci || r.dikunci, belumDibuka = !r.dibuka && !terkunci;
      const tujuan = bagian.find((b) => b.isi.some((x) => !x.final)) || bagian[0];
      const tautan = (b) => tautanPolut(r.periode_id, r.komponen_kode, b.isi[0].kelompok_no);
      return h("article", { class: `card exam kk-card kk-kartu-polut s-${belumDibuka ? "tutup" : KELAS_KARTU[r.status]}` },
        h("div", { class: "exam-top" }, belumDibuka ? h("span", { class: "badge dim", title: "Admin belum membuka penilaian komponen ini", text: "Belum dibuka" }) : badgeStatus(r.status),
          h("span", { class: "badge dim", text: r.komponen_nama })),
        h("div", null, h("h3", { text: "Tim Polut" }), h("span", { class: "muted small", text: `${orang.length} mahasiswa, satu utusan dari setiap kelompok. Penilaian dibagi per ${BAGIAN} orang.`
          + (r.komponen_kode === "shift1" ? "" : ` Nilai ${singkat(r.komponen_kode)} mereka adalah rata-rata nilai Anda dan nilai dosen kelompoknya.`) })),
        daftarBagian(bagian, r.jumlah_butir, tautan),
        h("div", { class: "split" }, barSkor(r, r.jumlah_anggota * r.jumlah_butir),
          h("a", { class: "btn btn-sm " + (terkunci || belumDibuka ? "btn-outline" : "btn-primary"), href: tautan(tujuan), text: teksBuka(r, terkunci, belumDibuka) })));
    }

    function kartuKelompok(r) {
      const total = r.jumlah_anggota * r.jumlah_butir;
      const terkunci = r.periode_dikunci || r.dikunci;
      const belumDibuka = !r.dibuka && !terkunci;
      const anggota = (r.anggota || []);
      const adaPolut = anggota.some(adalahPolut), terpisah = adaPolut && r.komponen_kode === "shift1", dirata = adaPolut && !terpisah && !!r.penilai_polut;
      return h("article", { class: `card exam kk-card s-${belumDibuka ? "tutup" : KELAS_KARTU[r.status]}` },
        h("div", { class: "exam-top" }, belumDibuka ? h("span", { class: "badge dim", title: "Admin belum membuka penilaian komponen ini", text: "Belum dibuka" }) : badgeStatus(r.status),
          h("span", { class: "badge dim", text: r.komponen_nama })),
        h("div", { class: "split" }, h("div", null, h("h3", { text: `Kelompok ${r.kelompok_no}` }), r.lokasi ? h("span", { class: "nim", text: `Lokasi ${r.lokasi}` }) : null),
          r.lokasi_id ? h("button", { type: "button", class: "btn btn-ghost btn-sm", text: "Peta lokasi", on: { click: () => petaLokasiDialog(r.lokasi_id, `Kelompok ${r.kelompok_no}`) } }) : null),
        h("ol", { class: "kk-anggota" }, anggota.map((a) => h("li", { class: a.status === "mundur" ? "mundur" : "" },
          h("span", { text: a.nama }), h("small", { text: a.nim + (a.status === "mundur" ? " · mundur" : "") }),
          adalahPolut(a) && (dirata || /^shift/.test(r.komponen_kode)) ? badgePolut() : null))),
        terpisah || dirata ? h("p", { class: "muted small", text: (terpisah ? polutTerpisah : polutDirata)(r.penilai_polut) }) : null,
        h("div", { class: "meta" },
          h("span", null, "Peran: ", h("b", { text: r.peran_penilai || "Penilai" })),
          h("span", null, "Tanggal: ", h("b", { text: tgl(r.tanggal) }))),
        h("div", { class: "split" },
          barSkor(r, total),
          h("a", { class: "btn btn-sm " + (terkunci || belumDibuka ? "btn-outline" : "btn-primary"), href: KR(`/nilai/${r.id}`), text: teksBuka(r, terkunci, belumDibuka) })));
    }

    /* ================================================================ FORMULIR NILAI */
    /** Nilai Shift 1–3, studio, dan ujian satu kelompok: satu formulir = satu kelompok × satu komponen. */
    async function viewNilai(penilaianId) {
      memuat();
      const { isAdmin, me } = F();
      const pen = (await q(SP().from("v_kk_penilaian").select("*").eq("id", penilaianId)))[0];
      if (!pen) return halamanError("Penilaian tidak ditemukan", "Data ini tidak ada atau Anda tidak memiliki akses.", h("a", { class: "btn btn-primary", href: KR(), text: "Kembali" }));
      const milikSaya = pen.penilai_id && pen.penilai_id === me.orang_id;
      const modeAdmin = !milikSaya;
      if (pen.polut) return location.replace(tautanPolut(pen.periode_id, pen.komponen_kode, pen.kelompok_no, modeAdmin));   // tim polut punya formulir sendiri
      if (modeAdmin && !isAdmin && !F().isPantau) return halamanError("Tidak diizinkan", "Anda bukan penilai kelompok ini.");
      const [butir, anggota, nilai, periode] = await Promise.all([
        butirKomponen(pen.komponen_id),
        q(SP().from("v_kk_anggota").select("*").eq("kelompok_id", pen.kelompok_id).order("urutan")),
        q(SP().from("kk_nilai").select("mahasiswa_id,butir_id,skor").eq("penilaian_id", penilaianId)),
        q(SP().from("kk_periode").select("id,nama,dikunci").eq("id", pen.periode_id).single()),
      ]);
      // soal pilihan (mis. Ujian Praktik: a/b/c/d) — opsional, dicatat per mahasiswa per butir
      const pilihanLama = butir.some(adaPilihan)
        ? await q(SP().from("kk_pilihan").select("mahasiswa_id,butir_id,kode").eq("penilaian_id", penilaianId)) : [];
      const komp = (await q(SP().from("v_kk_komponen").select("bobot,petunjuk,nama").eq("id", pen.komponen_id)))[0] || {};
      const bisaUbah = !periode.dikunci && !pen.dikunci && (milikSaya ? pen.dibuka : isAdmin);
      const kembaliKe = modeAdmin ? KR("/admin") : KR();

      // Shift 1: anggota tim polut dinilai penilainya sendiri → kolomnya tertutup dan diletakkan paling kanan
      const shift1 = pen.komponen_kode === "shift1", polut = anggota.find(adalahPolut);
      const dirata = !!polut && !shift1 && !!pen.penilai_polut;   // Studio: polut tetap dinilai di sini, lalu dirata-rata dengan nilai penilai tim polut
      const urut = shift1 && polut ? [...anggota.filter((a) => a !== polut), polut] : anggota;
      const kolom = urut.map((a, i) => ({ a, label: `Mhs ${i + 1}`, ubah: bisaUbah, rata: dirata && a === polut,
        lencana: a === polut && (dirata || /^shift/.test(pen.komponen_kode)) ? badgePolut() : null,
        tutup: a.status !== "aktif" ? "mundur" : shift1 && a === polut ? polutTerpisah(pen.penilai_polut) : null }));
      const nMundur = anggota.filter((a) => a.status !== "aktif").length, nDinilai = kolom.filter((k) => !k.tutup).length;

      async function bukaKunci() {
        const alasan = await dialog({ title: "Buka kunci nilai?", body: `Nilai ${pen.komponen_nama} Kelompok ${pen.kelompok_no} akan dapat diubah lagi.`,
          ok: "Buka kunci", danger: true, input: { label: "Alasan (wajib, tercatat)", required: true } });
        if (!alasan) return;
        try { await q(SP().rpc("kk_buka_kunci", { p_penilaian_id: penilaianId, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); viewNilai(penilaianId); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      formulirNilai({
        kepalaForm: [
          kembali(kembaliKe, modeAdmin ? "Kembali ke admin Kemah Kerja" : "Kembali ke daftar penilaian"),
          kepala(`Kemah Kerja · ${pen.komponen_nama}`, `Kelompok ${pen.kelompok_no}${pen.lokasi ? " · Lokasi " + pen.lokasi : ""}`,
            `${periode.nama} · ${pen.peran_penilai || "Penilai"}: ${pen.penilai_nama || "— (diisi admin)"}`,
            modeAdmin && bisaUbah ? h("span", { class: "mode-admin", text: pen.penilai_id ? "Mode admin: input atas nama penilai" : "Mode admin" }) : null)],
        komp: { ...komp, nama: pen.komponen_nama }, butir, kolom, nilai, pilihanLama, tanggal: pen.tanggal,
        infoAnggota: `${nDinilai} mahasiswa ${shift1 && polut ? "dinilai di sini, 1 tim polut dinilai terpisah" : "aktif"}` + (nMundur ? ` (${nMundur} mundur)` : ""),
        status: periode.dikunci ? h("div", { class: "notice info", text: "Periode Kemah Kerja ini sudah dikunci; nilai hanya dapat dilihat." })
          : pen.dikunci ? h("div", { class: "notice ok" }, `Nilai sudah terkirim dan terkunci${pen.dikirim_at ? " pada " + tgl(pen.dikirim_at.slice(0, 10)) : ""}.`,
              isAdmin ? h("button", { class: "btn btn-sm btn-danger", type: "button", style: { marginLeft: "auto" }, text: "Buka kunci", on: { click: bukaKunci } }) : " Hubungi admin bila perlu koreksi.")
            : !bisaUbah ? h("div", { class: "notice warn", text: milikSaya ? "Penilaian komponen ini belum dibuka oleh admin." : "Hanya admin Kemah Kerja yang dapat mengisi nilai atas nama penilai." })
              : pen.status === "draf" ? h("div", { class: "notice info", text: "Draf tersimpan. Lengkapi lalu kirim untuk mengunci nilai." }) : null,
        keterangan: dirata ? polutDirata(pen.penilai_polut) : null, catatan: pen.catatan,
        judulKirim: "Kirim & kunci nilai kelompok?",
        tanya: `Nilai ${pen.komponen_nama} untuk Kelompok ${pen.kelompok_no} (${nDinilai} mahasiswa) akan dikirim dan dikunci.`,
        async simpan(final, skor, pilihan, tanggal) {
          const arg = { p_penilaian_id: penilaianId, p_skor: skor, p_final: final, p_tanggal: tanggal };
          if (pilihan) arg.p_pilihan = pilihan;
          await q(SP().rpc("kk_kirim_nilai", arg));
        },
        setelah(final) {
          toast(final ? "Nilai kelompok terkirim dan dikunci." : "Draf tersimpan.", "ok");
          if (final) location.hash = kembaliKe; else viewNilai(penilaianId);
        },
      });
    }

    /** Nilai tim polut di satu komponen (?komp=shift1|studio), lima orang per halaman (Kelompok 1–5, 6–10, …). Admin/pemantau membukanya dengan ?semua=1. */
    async function viewPolut(periodeId, params) {
      memuat();
      const { isAdmin, isPantau, me } = F(), kode = params.get("komp") || "shift1";
      const [penilaian, anggota, periode] = await Promise.all([
        q(SP().from("v_kk_penilaian").select("*").eq("periode_id", periodeId).eq("komponen_kode", kode).eq("polut", true)),
        q(SP().from("v_kk_anggota").select("*").eq("periode_id", periodeId).eq("polut", true)),
        q(SP().from("kk_periode").select("id,nama,dikunci").eq("id", periodeId).single()),
      ]);
      const saya = penilaian.filter((p) => p.penilai_id && p.penilai_id === me.orang_id);
      const semua = isPantau && (params.get("semua") === "1" || !saya.length);
      if (!saya.length && !semua) return halamanError("Tidak diizinkan", `Anda bukan penilai tim polut di ${singkat(kode)} pada periode ini.`, h("a", { class: "btn btn-primary", href: KR(), text: "Kembali" }));
      const polut = Object.fromEntries(anggota.filter(adalahPolut).map((a) => [a.kelompok_id, a]));
      const orang = (semua ? penilaian : saya).filter((p) => polut[p.kelompok_id]).sort((a, b) => a.kelompok_no - b.kelompok_no)
        .map((p) => ({ ...polut[p.kelompok_id], p, terisi: p.jumlah_terisi, final: p.dikunci }));
      const kembaliKe = !semua ? KR() : isAdmin ? KR("/admin") : KR("/rekap");
      if (!orang.length) return halamanError("Belum ada tim polut", "Belum ada anggota tim polut yang penilainya ditentukan pada periode ini.", h("a", { class: "btn btn-primary", href: kembaliKe, text: "Kembali" }));

      const bagian = bagiPolut(orang), tautan = (b) => tautanPolut(periodeId, kode, b.isi[0].kelompok_no, semua);
      const ini = bagian.find((b) => b.isi.some((x) => String(x.kelompok_no) === params.get("kel"))) || bagian.find((b) => b.isi.some((x) => !x.final)) || bagian[0];
      const p0 = ini.isi[0].p;
      const [butir, nilai, komp] = await Promise.all([
        butirKomponen(p0.komponen_id),
        q(SP().from("kk_nilai").select("mahasiswa_id,butir_id,skor").in("penilaian_id", ini.isi.map((x) => x.p.id))),
        q(SP().from("v_kk_komponen").select("bobot,petunjuk,nama").eq("id", p0.komponen_id)),
      ]);
      const boleh = (x) => !periode.dikunci && !x.final && (x.p.penilai_id === me.orang_id ? x.p.dibuka : isAdmin);
      const terbuka = ini.isi.filter(boleh), nFinal = ini.isi.filter((x) => x.final).length;
      async function bukaKunci(x) {
        const alasan = await dialog({ title: "Buka kunci nilai?", body: `Nilai ${singkat(kode)} ${x.nama} (tim polut Kelompok ${x.kelompok_no}) akan dapat diubah lagi.`,
          ok: "Buka kunci", danger: true, input: { label: "Alasan (wajib, tercatat)", required: true } });
        if (!alasan) return;
        try { await q(SP().rpc("kk_buka_kunci", { p_penilaian_id: x.p.id, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); viewPolut(periodeId, params); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      const kolom = ini.isi.map((x) => ({ a: x, label: `Kel ${x.kelompok_no}`, ubah: boleh(x), rata: kode !== "shift1",
        lencana: x.final ? [h("span", { class: "badge ok kk-mini", text: "Terkirim" }),
          isAdmin && !periode.dikunci ? h("button", { class: "btn btn-ghost btn-sm kk-buka", type: "button", text: "Buka kunci", "aria-label": `Buka kunci nilai ${x.nama}`, on: { click: () => bukaKunci(x) } }) : null] : null }));
      const penilai = [...new Set(ini.isi.map((x) => x.p.penilai_nama || "belum ditentukan"))].join(", ");
      formulirNilai({
        kepalaForm: [
          kembali(kembaliKe, !semua ? "Kembali ke daftar penilaian" : isAdmin ? "Kembali ke admin Kemah Kerja" : "Kembali ke rekap nilai"),
          kepala(`Kemah Kerja · ${p0.komponen_nama}`, `Tim Polut · Kelompok ${ini.label}`, `${periode.nama} · Penilai: ${penilai}`,
            semua && terbuka.length ? h("span", { class: "mode-admin", text: "Mode admin: input atas nama penilai" }) : null),
          bagian.length > 1 ? daftarBagian(bagian, butir.length, tautan, ini) : null],
        komp: { ...komp[0], nama: p0.komponen_nama }, butir, kolom, nilai, pilihanLama: [], tanggal: (ini.isi.find((x) => x.p.tanggal) || ini.isi[0]).p.tanggal,
        infoAnggota: `${ini.isi.length} dari ${orang.length} mahasiswa tim polut${bagian.length > 1 ? ` (bagian ${bagian.indexOf(ini) + 1} dari ${bagian.length})` : ""}`,
        status: periode.dikunci ? h("div", { class: "notice info", text: "Periode Kemah Kerja ini sudah dikunci; nilai hanya dapat dilihat." })
          : nFinal === ini.isi.length ? h("div", { class: "notice ok", text: `Nilai Kelompok ${ini.label} sudah terkirim dan terkunci.${isAdmin ? "" : " Hubungi admin bila perlu koreksi."}` })
            : !terbuka.length ? h("div", { class: "notice warn", text: semua ? "Hanya admin Kemah Kerja yang dapat mengisi nilai atas nama penilai." : "Penilaian komponen ini belum dibuka oleh admin." })
              : nFinal ? h("div", { class: "notice info", text: `${nFinal} dari ${ini.isi.length} mahasiswa di bagian ini sudah terkirim; kolomnya terkunci.` })
                : ini.isi.some((x) => x.terisi) ? h("div", { class: "notice info", text: "Draf tersimpan. Lengkapi lalu kirim untuk mengunci nilai." }) : null,
        keterangan: kode === "shift1" ? null : `Nilai ${singkat(kode)} tim polut adalah rata-rata nilai di halaman ini dan nilai dosen kelompoknya.`,
        judulKirim: "Kirim & kunci nilai tim polut?",
        tanya: `Nilai ${singkat(kode)} tim polut Kelompok ${rentang(terbuka.map((x) => x.kelompok_no))} (${terbuka.length} mahasiswa) akan dikirim dan dikunci.`,
        simpan: (final, skor, _pilihan, tanggal) => q(SP().rpc("kk_kirim_polut", { p_final: final, p_tanggal: tanggal,
          p_data: terbuka.map((x) => ({ penilaian_id: x.p.id, skor: { [x.mahasiswa_id]: skor[x.mahasiswa_id] } })) })),
        setelah(final) {
          if (!final) { toast("Draf tersimpan.", "ok"); return viewPolut(periodeId, params); }
          const sisa = bagian.filter((b) => b !== ini && b.isi.some((x) => !x.final));   // bagian berikutnya dulu, lalu yang terlewat di depan
          const lanjut = sisa.find((b) => bagian.indexOf(b) > bagian.indexOf(ini)) || sisa[0];
          toast(`Nilai tim polut Kelompok ${ini.label} terkirim dan dikunci.${lanjut ? ` Lanjut ke Kelompok ${lanjut.label}.` : ""}`, "ok");
          location.hash = lanjut ? tautan(lanjut) : kembaliKe;
        },
      });
    }

    const butirKomponen = (id) => q(SP().from("kk_butir").select("id,no,pi,clo,uraian,rubrik,bobot,pilihan").eq("komponen_id", id).order("no"));
    const adaPilihan = (b) => Array.isArray(b.pilihan) && b.pilihan.length > 0;

    /**
     * Perender formulir: matriks skor (baris = butir, kolom = mahasiswa), total, serta tombol draf dan kirim.
     * kolom: { a, label, ubah, lencana, tutup, rata }; tutup = alasan mahasiswa tidak dinilai di sini ("mundur" atau kalimat untuk tim polut),
     * rata = nilainya nanti dirata-rata dengan penilai lain, jadi kontribusinya tidak dihitung dari formulir ini.
     * simpan(final, skor, pilihan, tanggal) mengirim ke server; setelah(final) dijalankan bila berhasil.
     */
    function formulirNilai(o) {
      const { komp, butir, kolom, nilai, pilihanLama } = o;
      const dinilai = kolom.filter((k) => !k.tutup).map((k) => k.a), isian = kolom.filter((k) => !k.tutup && k.ubah).map((k) => k.a);
      const bisaUbah = isian.length > 0, dirata = new Set(kolom.filter((k) => k.rata).map((k) => k.a));
      const butirPilihan = butir.filter(adaPilihan);
      const lama = {}, lamaPilihan = {};
      nilai.forEach((n) => { lama[n.mahasiswa_id + "|" + n.butir_id] = n.skor; });
      pilihanLama.forEach((x) => { lamaPilihan[x.mahasiswa_id + "|" + x.butir_id] = x.kode; });
      const sumBobot = butir.reduce((a, b) => a + Number(b.bobot), 0);
      dirty = false;

      // --- matriks: baris = butir, kolom = mahasiswa
      const inp = {};       // `${mhs}|${butir}` → input
      const selPilihan = {}; // `${mhs}|${butir}` → <select> soal pilihan
      const kolNilai = {}, kolKontrib = {};
      const kelasTutup = (k) => !k.tutup ? "" : k.tutup === "mundur" ? " mundur" : " terpisah";
      const thMhs = kolom.map((k) => h("th", { class: "kk-mhs" + kelasTutup(k), scope: "col" },
        h("span", { class: "kk-idx", text: k.label }), h("b", { text: k.a.nama }), h("small", { text: k.a.nim + (k.a.status !== "aktif" ? " · mundur" : "") }), k.lencana || null));
      const barisButir = butir.map((b, baris) => {
        const rub = Array.isArray(b.rubrik) && b.rubrik.length ? h("details", { class: "kk-rubrik" }, h("summary", { text: "Lihat rubrik" }),
          h("ul", null, b.rubrik.map((t, i) => h("li", null, h("b", { text: LEVEL[i] || "" }), h("span", { text: t }))))) : null;
        const sel = kolom.map((k) => {
          const a = k.a;
          if (k.tutup === "mundur") return h("td", { class: "kk-cell mundur", text: "—" });
          if (k.tutup) return baris ? null : h("td", { class: "kk-cell terpisah", rowSpan: butir.length }, h("p", { text: k.tutup }));   // satu sel setinggi tabel
          const kunci = a.mahasiswa_id + "|" + b.id;
          const el = h("input", { class: "input", type: "number", inputmode: "decimal", min: "0", max: "100", step: "0.01",
            value: lama[kunci] ?? "", readOnly: !k.ubah, "aria-label": `Skor ${b.pi || "butir " + b.no} untuk ${a.nama}`,
            on: { input: () => { dirty = true; hitung(); }, keydown: (e) => pindahFokus(e, b, a) } });
          inp[kunci] = el;
          if (!adaPilihan(b)) return h("td", { class: "kk-cell" }, el);
          const sp = h("select", { class: "input kk-soal", disabled: !k.ubah, "aria-label": `Soal pilihan ${b.no - butirPilihan[0].no + 1} untuk ${a.nama}`,
            title: "Soal pilihan yang diujikan (opsional)", on: { change: () => { dirty = true; segarkanPilihan(); } } },
            h("option", { value: "", text: "— soal —" }),
            b.pilihan.map((x) => h("option", { value: x.kode, text: `${x.kode}) ${x.singkat || x.label}`, title: x.label, selected: lamaPilihan[kunci] === x.kode })));
          selPilihan[kunci] = sp;
          return h("td", { class: "kk-cell kk-cell-soal" }, sp, el);
        });
        const samakan = isian.length > 1 ? h("button", { type: "button", class: "btn btn-ghost btn-sm kk-same", title: "Salin skor mahasiswa pertama ke semua mahasiswa di baris ini",
          text: "Samakan", on: { click: () => {
            const src = dinilai.map((a) => inp[a.mahasiswa_id + "|" + b.id].value).find((v) => v !== "");
            if (src === undefined) return toast("Isi dulu skor salah satu mahasiswa pada baris ini.");
            isian.forEach((a) => { inp[a.mahasiswa_id + "|" + b.id].value = src; }); dirty = true; hitung();
          } } }) : null;
        return h("tr", null,
          h("th", { class: "kk-butir", scope: "row" },
            h("div", { class: "kk-butir-head" }, b.pi ? h("span", { class: "badge", text: b.pi }) : h("span", { class: "badge dim", text: "#" + b.no }),
              h("span", { class: "muted small", text: `bobot ${Number(b.bobot)}` }), samakan),
            h("div", { class: "kk-uraian", text: b.uraian }),
            adaPilihan(b) ? h("div", { class: "muted small", text: `Catat soal (${b.pilihan.map((x) => x.kode).join("/")}) di kolom tiap mahasiswa — opsional.` }) : null,
            b.clo ? h("div", { class: "muted small", text: b.clo }) : null, rub),
          sel);
      });
      const kakiNilai = h("tr", { class: "kk-foot" }, h("th", { scope: "row", text: "Nilai komponen (0–100)" }),
        kolom.map((k) => { const el = h("b", { text: "—" }); kolNilai[k.a.mahasiswa_id] = el; return h("td", { class: "num" }, el); }));
      const kakiKontrib = h("tr", { class: "kk-foot" }, h("th", { scope: "row", text: `Kontribusi ke nilai akhir (bobot ${Number(komp.bobot || 0)}%)` }),
        kolom.map((k) => { const el = h("span", { text: "—" }); kolKontrib[k.a.mahasiswa_id] = el; return h("td", { class: "num small" }, el); }));
      const terisiEl = h("b", { text: "—" });

      // --- panel soal pilihan: daftar soal + berapa mahasiswa yang sudah diuji dengan tiap soal
      const daftarSoal = butirPilihan.length ? butirPilihan[0].pilihan : [];
      const hitungSoal = {};
      const panelSoal = butirPilihan.length ? h("section", { class: "kk-soal-panel", "aria-label": "Soal pilihan" },
        h("div", { class: "kk-soal-judul" }, h("b", { text: `Soal pilihan — penguji menentukan ${butirPilihan.length} soal berbeda untuk setiap mahasiswa` }),
          h("span", { class: "muted small", text: "Mencatat soal di kolom tiap mahasiswa bersifat opsional; yang wajib tetap skornya." })),
        h("ol", { class: "kk-soal-daftar" }, daftarSoal.map((x) => {
          const n = h("span", { class: "kk-soal-n" });
          hitungSoal[x.kode] = n;
          return h("li", { "data-kode": x.kode }, h("span", { class: "kk-soal-kode", text: x.kode }), h("span", { class: "kk-soal-label", text: x.label }), n);
        })),
        h("p", { class: "kk-soal-ringkas small" })) : null;
      function segarkanPilihan() {
        if (!butirPilihan.length) return;
        const jumlah = {}, dicatat = new Set();
        dinilai.forEach((a) => {
          const dipakai = butirPilihan.map((b) => selPilihan[a.mahasiswa_id + "|" + b.id].value).filter(Boolean);
          dipakai.forEach((kd) => { jumlah[kd] = (jumlah[kd] || 0) + 1; dicatat.add(a.mahasiswa_id); });
          butirPilihan.forEach((b) => {   // satu mahasiswa tidak boleh mendapat soal yang sama dua kali
            const sel = selPilihan[a.mahasiswa_id + "|" + b.id];
            [...sel.options].forEach((op) => { op.disabled = !!op.value && op.value !== sel.value && dipakai.includes(op.value); });
          });
        });
        // Penguji hanya memilih sebagian soal, jadi yang tidak dipilih ditulis "tidak diujikan" (bukan "belum": ujiannya sudah tuntas).
        // Selama belum ada soal yang dicatat, kartunya tanpa keterangan.
        const tidak = daftarSoal.filter((x) => !jumlah[x.kode]).map((x) => x.kode);
        daftarSoal.forEach((x) => {
          const n = jumlah[x.kode] || 0;
          hitungSoal[x.kode].textContent = n ? `diujikan ke ${n} mhs` : dicatat.size ? "tidak diujikan" : "";
          hitungSoal[x.kode].classList.toggle("ok", n > 0);
        });
        panelSoal.querySelector(".kk-soal-ringkas").textContent = !dicatat.size
          ? "Belum ada soal pilihan yang dicatat di kelompok ini."
          : `Dicatat untuk ${dicatat.size} dari ${dinilai.length} mahasiswa aktif.` + (tidak.length ? ` Tidak diujikan di kelompok ini: ${tidak.join(", ")}.` : " Semua soal pilihan sudah diujikan.");
      }
      function bacaPilihan() {
        if (!butirPilihan.length) return null;
        const out = {};
        isian.forEach((a) => { out[a.mahasiswa_id] = Object.fromEntries(butirPilihan.map((b) => [b.id, selPilihan[a.mahasiswa_id + "|" + b.id].value || null])); });
        return out;
      }

      function pindahFokus(e, b, a) {
        if (e.key !== "Enter") return;
        e.preventDefault();
        const bi = butir.indexOf(b), ai = isian.indexOf(a);
        const next = e.shiftKey ? (butir[bi - 1] ? [butir[bi - 1], a] : null) : (butir[bi + 1] ? [butir[bi + 1], a] : isian[ai + 1] ? [butir[0], isian[ai + 1]] : null);
        if (next) inp[next[1].mahasiswa_id + "|" + next[0].id].focus();
      }
      /** Skor yang dapat diubah saja yang dikirim; hitungan terisi mencakup semua kolom yang dinilai. */
      function bacaSkor() {
        let terisi = 0, salah = 0;
        const skor = {};
        dinilai.forEach((a) => {
          const m = {}; let sb = 0, sw = 0, n = 0;
          butir.forEach((b) => {
            const el = inp[a.mahasiswa_id + "|" + b.id];
            const raw = el.value.trim();
            const v = raw === "" ? null : Number(raw);
            const ok = v === null || (Number.isFinite(v) && v >= 0 && v <= 100);
            el.classList.toggle("invalid", !ok);
            if (!ok) salah++;
            m[b.id] = ok ? v : null;
            if (v !== null && ok) { terisi++; n++; sb += Number(b.bobot) * v; sw += Number(b.bobot); }
          });
          if (isian.includes(a)) skor[a.mahasiswa_id] = m;
          const lengkap = n === butir.length;
          kolNilai[a.mahasiswa_id].textContent = sw ? f2(sb / sw) + (lengkap ? "" : "*") : "—";
          kolKontrib[a.mahasiswa_id].textContent = !lengkap ? "—" : dirata.has(a) ? "dirata-rata" : f2(Number(komp.bobot) * (sb / sumBobot) / 100);
        });
        return { skor, terisi, total: dinilai.length * butir.length, salah };
      }
      function hitung() { const r = bacaSkor(); terisiEl.textContent = `${r.terisi}/${r.total}`; return r; }

      const fTanggal = h("input", { class: "input", type: "date", value: o.tanggal || "", readOnly: !bisaUbah, style: { maxWidth: "200px" } });
      async function kirim(final) {
        const r = hitung();
        const pilihan = bacaPilihan();
        const adaCatatan = pilihan && Object.values(pilihan).some((m) => Object.values(m).some(Boolean));
        if (r.salah) return toast("Ada skor di luar 0–100. Perbaiki kotak yang berwarna merah.", "bad");
        if (final && r.terisi < r.total) return toast(`Masih ada ${r.total - r.terisi} skor kosong. Lengkapi semua butir untuk semua mahasiswa.`, "bad");
        if (!final && r.terisi === 0 && !nilai.length && !adaCatatan && !pilihanLama.length) return toast("Belum ada skor yang diisi.");
        if (final && !(await dialog({ title: o.judulKirim, body: `${o.tanya} Perubahan setelah ini memerlukan bantuan admin.`, ok: "Ya, kirim nilai" }))) return;
        btns.forEach((b) => (b.disabled = true));
        try { await o.simpan(final, r.skor, pilihan, fTanggal.value || null); }
        catch (e) { toast(pesanError(e), "bad"); btns.forEach((b) => (b.disabled = false)); return; }
        dirty = false;
        o.setelah(final);
      }
      const btnDraf = h("button", { class: "btn btn-outline", type: "button", text: "Simpan draf", on: { click: () => kirim(false) } });
      const btnKirim = h("button", { class: "btn btn-primary", type: "button", text: "Kirim & kunci nilai", on: { click: () => kirim(true) } });
      const btnCetak = h("button", { class: "btn btn-ghost", type: "button", text: "Cetak", on: { click: () => window.print() } });
      const btns = [btnDraf, btnKirim];

      tampil(
        ...o.kepalaForm,
        h("div", { class: "card" },
          h("dl", { class: "kv" },
            h("dt", { text: "Komponen" }), h("dd", { text: `${komp.nama} — ${Number(komp.bobot || 0)}% dari nilai akhir KK` }),
            h("dt", { text: "Anggota" }), h("dd", { text: o.infoAnggota }),
            h("dt", { text: "Tanggal penilaian" }), h("dd", null, bisaUbah ? fTanggal : tgl(o.tanggal)),
            h("dt", { text: "Skala" }), h("dd", { text: "Setiap butir 0–100. Nilai komponen = rerata berbobot butir (bobot tertera di setiap butir)." }),
            komp.petunjuk ? h("dt", { text: "Petunjuk" }) : null,
            komp.petunjuk ? h("dd", null, h("details", { class: "kk-rubrik", open: window.innerWidth > 760 }, h("summary", { text: "Tampilkan petunjuk" }), h("p", { text: komp.petunjuk }))) : null)),
        h("div", { style: { marginTop: "16px" } }, o.status, o.keterangan ? h("div", { class: "notice info", text: o.keterangan }) : null, o.catatan ? h("div", { class: "notice warn", style: { whiteSpace: "pre-wrap" }, text: o.catatan }) : null),
        panelSoal,
        bisaUbah ? h("p", { class: "muted small", style: { margin: "0 0 8px" }, text: "Tips: Enter pindah ke butir berikutnya; tombol “Samakan” menyalin skor ke semua mahasiswa pada baris itu." }) : null,
        h("div", { class: "table-wrap kk-wrap" }, h("table", { class: "kk-matrix" },
          h("thead", null, h("tr", null, h("th", { class: "kk-butir", scope: "col", text: "Butir penilaian" }), thMhs)),
          h("tbody", null, barisButir),
          h("tfoot", null, kakiNilai, kakiKontrib))),
        h("p", { class: "muted small", style: { marginTop: "6px" }, text: "* nilai sementara (belum semua butir terisi)." }),
        h("div", { class: "scorebar" },
          h("span", { class: "total" }, "Skor terisi:", terisiEl),
          h("div", { class: "actions" }, btnCetak, bisaUbah ? btnDraf : null, bisaUbah ? btnKirim : null)));
      hitung();
      segarkanPilihan();
    }

    /* ================================================================ REKAP */
    async function viewRekap() {
      const { isPantau, lvl } = F();
      if (!isPantau) return halamanError("Tidak diizinkan", "Rekap nilai hanya untuk admin dan pemantau Kemah Kerja.");
      memuat();
      const periode = await daftarPeriode();
      const aktif = periodeAktif(periode);
      if (!aktif) return halamanError("Belum ada periode", "Belum ada periode Kemah Kerja.");
      const [komp, rekap, pen] = await Promise.all([
        komponenPeriode(aktif.id),
        q(SP().rpc("kk_rekap", { p_periode_id: aktif.id })),
        q(SP().from("v_kk_penilaian").select("*").eq("periode_id", aktif.id)),
      ]);
      const fr = stK("rekap:" + aktif.id, { tab: "nilai", cari: "", kel: "", lengkap: "", urut: "kelompok", page: 1, size: 50 });
      const data = rekap;
      const adaPolut = data.some((r) => r.polut);
      const huruf = {};
      data.forEach((r) => { if (r.huruf) huruf[r.huruf] = (huruf[r.huruf] || 0) + 1; });
      const nilaiK = (r, k) => (r.komponen && r.komponen[k.kode]) || {};   // bagian: nilai tiap penilai bila komponennya dinilai dua orang (Studio tim polut)
      const adaRata = data.some((r) => komp.some((k) => nilaiK(r, k).bagian));
      const ketNilai = (x) => x.bagian ? "Rata-rata: " + x.bagian.map((b) => `${b.polut ? "penilai tim polut" : "dosen kelompok"} ${b.terisi ? f2(b.nilai) : "belum menilai"}`).join(", ") : x.final ? "" : "belum final";

      const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
      function saring() {
        const c = fr.cari.toLowerCase();
        let rows = data.filter((r) => (!c || [r.nama, r.nim, r.lokasi, "kelompok " + r.kelompok_no].some((x) => String(x || "").toLowerCase().includes(c)))
          && (!fr.kel || (fr.kel === "polut" ? r.polut : String(r.kelompok_no) === fr.kel))
          && (!fr.lengkap || (fr.lengkap === "ya" ? r.nilai_akhir !== null : r.nilai_akhir === null)));
        if (fr.urut === "nama") rows.sort((a, b) => String(a.nama).localeCompare(String(b.nama), "id"));
        else if (fr.urut === "nilai") rows.sort((a, b) => (b.nilai_akhir ?? -1) - (a.nilai_akhir ?? -1));
        else rows.sort((a, b) => a.kelompok_no - b.kelompok_no || String(a.nama).localeCompare(String(b.nama), "id"));
        return rows;
      }
      function isiTabel() {
        const rows = saring();
        info.textContent = `${rows.length} dari ${data.length} mahasiswa`;
        const awal = (fr.page - 1) * fr.size;
        isiUlang(tbody, ...potong(rows, fr).map((r, i) => h("tr", { class: "click", tabindex: 0, on: { click: () => detail(r), keydown: (e) => e.key === "Enter" && detail(r) } },
          h("td", { class: "muted", text: awal + i + 1 }), h("td", { class: "num", text: r.kelompok_no }), h("td", { class: "nowrap", text: r.nim }),
          h("td", { class: "kk-nama" }, h("div", { text: r.nama }), r.status !== "aktif" ? h("span", { class: "badge dim", text: "mundur" }) : null, r.polut ? badgePolut() : null),
          komp.map((k) => { const x = nilaiK(r, k); return h("td", { class: "num" + (x.final ? "" : " kk-draf"), title: ketNilai(x), text: x.terisi ? f2(x.nilai) : "—" }); }),
          h("td", { class: "num", text: r.nilai_akhir === null ? "—" : f2(r.nilai_akhir) }),
          h("td", null, r.huruf ? h("span", { class: "badge " + (r.semua_final ? "ok" : "warn"), text: r.huruf }) : h("span", { class: "badge dim", text: "Belum lengkap" })))));
        isiUlang(pagerBox, pager(rows.length, fr, isiTabel, [25, 50, 100, 200]));
      }
      function detail(r) {
        const pk = pen.filter((p) => p.kelompok_id === r.kelompok_id);
        dialog({ title: `${r.nama} · Kelompok ${r.kelompok_no}`, body: null, ok: "Tutup" });
        const body = $("#dialog .dlg-body");
        $("#dialog .dlg-foot .btn-outline").hidden = true;
        $("#dialog").classList.add("wide");
        body.append(
          h("p", { class: "muted" }, `${r.nim}${r.lokasi ? " · Lokasi " + r.lokasi : ""}`, r.polut ? [" ", badgePolut()] : null),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Komponen", "Bobot", "Nilai", "Kontribusi", "Penilai", "Status"].map((t) => h("th", { text: t })))),
            h("tbody", null, komp.flatMap((k) => {
              const terpisah = !!r.polut && k.kode === "shift1";   // Shift 1 tim polut dinilai penilainya sendiri
              const x = nilaiK(r, k), cari = (polut) => pk.find((y) => y.komponen_kode === k.kode && !!y.polut === polut) || {}, p = cari(terpisah);
              const angka = (y) => h("td", { class: "num", text: y.terisi ? f2(y.nilai) + (y.terisi < y.jumlah_butir ? "*" : "") : "—" });
              const status = (y) => h("td", null, y.status ? badgeStatus(y.status) : h("span", { class: "badge dim", text: "Belum ditugaskan" }));
              return [h("tr", null, h("td", { text: k.nama + (terpisah ? " (Tim Polut)" : "") }), h("td", { class: "num", text: Number(k.bobot) + "%" }), angka(x),
                h("td", { class: "num", text: x.terisi === x.jumlah_butir ? f2(x.kontribusi) : "—" }),
                h("td", { class: "small", text: x.bagian ? "Rata-rata dua penilai" : p.penilai_nama || (k.pengisi === "admin" ? "Admin" : "—") }),
                x.bagian ? h("td", null, h("span", { class: "badge " + (x.final ? "ok" : "warn"), text: x.final ? "Nilai terkirim" : "Belum lengkap" })) : status(p)),
              ...(x.bagian || []).map((b) => { const pb = cari(b.polut); return h("tr", { class: "kk-dua-penilai" }, h("td", { text: b.polut ? "Penilai tim polut" : "Dosen kelompok" }), h("td"), angka(b), h("td"),
                h("td", { class: "small", text: pb.penilai_nama || "—" }), status(pb)); })];
            })),
            h("tfoot", null, h("tr", null, h("th", { colspan: 3, text: "Nilai akhir" }), h("th", { class: "num", text: f2(r.nilai_akhir) }),
              h("th", { colspan: 2 }, r.huruf ? h("span", { class: "badge ok", text: r.huruf }) : "—"))))));
        $("#dialog").addEventListener("close", () => $("#dialog").classList.remove("wide"), { once: true });
      }
      function csv() {
        const rows = saring();
        unduhCsv(`Rekap Nilai Kemah Kerja ${aktif.kode.replace("/", "-")} ${tglLokal()}.csv`,
          ["Kelompok", "Lokasi", "NIM", "Nama", "Status", ...komp.map((k) => `${k.nama} (${Number(k.bobot)}%)`), "Nilai Akhir", "Huruf", ...(adaPolut ? ["Tim Polut"] : [])],
          rows.map((r) => [r.kelompok_no, r.lokasi, r.nim, r.nama, r.status, ...komp.map((k) => { const x = nilaiK(r, k); return x.terisi ? Number(x.nilai).toFixed(2) : ""; }),
            r.nilai_akhir ?? "", r.huruf ?? "", ...(adaPolut ? [r.polut ? "Ya" : ""] : [])]));
      }
      const reset = () => { fr.page = 1; isiTabel(); };
      const kelOpsi = [...new Set(data.map((r) => r.kelompok_no))].sort((a, b) => a - b);
      const isiNilai = h("div", null,
        h("div", { class: "stats" },
          h("div", { class: "stat" }, h("b", { text: data.length }), h("span", { text: "Mahasiswa" })),
          h("div", { class: "stat" }, h("b", { text: data.filter((r) => r.nilai_akhir !== null).length }), h("span", { text: "Nilai akhir lengkap" })),
          h("div", { class: "stat warn" }, h("b", { text: data.filter((r) => r.nilai_akhir === null).length }), h("span", { text: "Belum lengkap" })),
          Object.entries(huruf).sort().map(([k, n]) => h("div", { class: "stat" }, h("b", { text: n }), h("span", { text: "Huruf " + k })))),
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, lokasi…", value: fr.cari, on: { input: (e) => { fr.cari = e.target.value; reset(); } } }),
          h("select", { class: "input", on: { change: (e) => { fr.kel = e.target.value; reset(); } } }, h("option", { value: "", text: "Semua kelompok" }),
            adaPolut ? h("option", { value: "polut", text: "Tim polut saja", selected: fr.kel === "polut" }) : null,
            kelOpsi.map((k) => h("option", { value: String(k), text: "Kelompok " + k, selected: fr.kel === String(k) }))),
          h("select", { class: "input", on: { change: (e) => { fr.lengkap = e.target.value; reset(); } } },
            [["", "Semua nilai"], ["ya", "Nilai lengkap"], ["tidak", "Belum lengkap"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.lengkap === k }))),
          h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { fr.urut = e.target.value; reset(); } } },
            [["kelompok", "Urut: Kelompok"], ["nama", "Urut: Nama A–Z"], ["nilai", "Urut: Nilai tertinggi"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.urut === k }))),
          info),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, h("th", { text: "#" }), h("th", { class: "num", text: "Kel" }), h("th", { text: "NIM" }), h("th", { text: "Nama" }),
            komp.map((k) => h("th", { class: "num", title: k.nama, text: `${singkat(k)} ${Number(k.bobot)}%` })),
            h("th", { class: "num", text: "Nilai Akhir" }), h("th", { text: "Huruf" }))),
          tbody)),
        pagerBox,
        h("p", { class: "muted small", style: { marginTop: "8px" }, text: "Angka abu-abu = penilaian belum final. Nilai akhir muncul bila semua butir semua komponen terisi; huruf kuning = ada komponen yang belum final."
          + (adaRata ? " Nilai Studio tim polut = rata-rata dosen kelompok dan penilai tim polut; rinciannya tampil saat barisnya diklik." : "") }));
      const isiProgres = h("div");
      const tabs = h("div", { class: "tabs", role: "tablist" },
        [["nilai", "Rekap nilai"], ["progres", "Progres penilaian"]].map(([k, l]) => h("button", { type: "button", role: "tab", class: fr.tab === k ? "active" : "", dataset: { k },
          on: { click: () => bukaTab(k) } }, l)));
      // Progres dimuat hanya saat tab dibuka (rekap tampil lebih cepat)
      let progresDimuat = false;
      async function bukaTab(k) {
        fr.tab = k;
        $$(".tabs button").forEach((b) => b.classList.toggle("active", b.dataset.k === k));
        isiNilai.hidden = k !== "nilai"; isiProgres.hidden = k !== "progres";
        if (k === "progres" && !progresDimuat) {
          progresDimuat = true;
          isiUlang(isiProgres, h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
          try { isiUlang(isiProgres, await matriksProgres(aktif, komp, false)); }
          catch (e) { progresDimuat = false; isiUlang(isiProgres, h("div", { class: "notice bad", text: pesanError(e) })); }
        }
      }
      tampil(
        kepala("Kemah Kerja · Rekapitulasi", "Rekap Nilai Kemah Kerja", lvl === "pemantau" ? "Mode pemantau: hanya melihat. Klik baris untuk rincian." : "Klik baris untuk rincian per komponen.",
          h("div", { class: "actions" }, pilihPeriode(periode, aktif, viewRekap), h("button", { class: "btn btn-outline", type: "button", text: "Unduh CSV", on: { click: csv } }))),
        tabs, isiNilai, isiProgres);
      bukaTab(fr.tab);
      isiTabel();
    }

    /** Matriks kelompok × komponen (status & penilai). admin=true → sel bisa diklik untuk mengelola. */
    async function matriksProgres(periode, komp, admin, onUbah) {
      const [kel, pen, ang] = await Promise.all([
        q(SP().from("kk_kelompok").select("id,no,lokasi,catatan").eq("periode_id", periode.id).order("no")),
        q(SP().from("v_kk_penilaian").select("*").eq("periode_id", periode.id)),
        q(SP().from("v_kk_anggota").select("*").eq("periode_id", periode.id).order("urutan")),
      ]);
      const fs = stK("progres:" + periode.id + (admin ? ":a" : ""), { cari: "", saring: "", page: 1, size: 20 });
      const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
      const angBy = {}, polutKel = {};   // polutKel: anggota tim polut tiap kelompok
      ang.forEach((a) => { (angBy[a.kelompok_id] ||= []).push(a); if (adalahPolut(a)) polutKel[a.kelompok_id] = a; });
      const timPolut = kel.map((k) => polutKel[k.id]).filter(Boolean), penTim = ringkasPolut(pen);
      const kompTim = timPolut.length ? komp.filter((k) => PENILAI_POLUT[k.kode] || penTim[k.kode]) : [];   // sel baris Tim Polut yang ikut dihitung: Shift 1, dan Studio bila penilainya ditentukan
      const penBy = {}, penKel = pen.filter((p) => !p.polut);
      penKel.forEach((p) => { penBy[p.kelompok_id + "|" + p.komponen_kode] = p; });
      const n = (st) => penKel.filter((p) => p.status === st).length + kompTim.filter((k) => (penTim[k.kode] || { status: "belum" }).status === st).length;
      const belumTugas = kel.length * komp.filter((k) => k.pengisi === "penilai").length - penKel.filter((p) => p.pengisi === "penilai" && p.penilai_id).length
        + kompTim.filter((k) => !(penTim[k.kode] && penTim[k.kode].penilai_id)).length;
      const selKomp = (isi, title, klik) => h("td", { class: "kk-sel" }, klik ? h("button", { type: "button", class: "kk-selbtn", title, on: { click: klik } }, isi) : isi);
      function sel(k, kp) {
        const p = penBy[k.id + "|" + kp.kode];
        return selKomp(p ? [h("span", { class: "kk-kode", text: p.penilai_kode || (kp.pengisi === "admin" ? "Admin" : "—") }), badgeStatus(p.status),
          p.jumlah_terisi && p.status !== "final" ? h("small", { class: "muted", text: `${p.jumlah_terisi}/${p.jumlah_anggota * p.jumlah_butir}` }) : null]
          : [h("span", { class: "badge dim", text: kp.pengisi === "admin" ? "Belum diisi" : "Belum ditugaskan" })],
          `Kelola ${kp.nama} kelompok ${k.no}`, admin && (() => kelolaPenilaian(periode, k, kp, p, onUbah)));
      }
      /** Satu baris untuk seluruh tim polut, di atas kelompok pertama. */
      function barisTim() {
        const strip = () => h("span", { class: "muted", text: "—" });
        return h("tr", { class: "kk-baris-polut" }, h("td", null, h("b", { text: "Tim Polut" })),
          h("td", { class: "small" }, h("details", null, h("summary", { text: `${timPolut.length} mahasiswa` }),
            h("ul", { class: "kk-anggota" }, timPolut.map((a) => h("li", null, h("span", { text: a.nama }), h("small", { text: "Kel " + a.kelompok_no })))))),
          komp.map((kp) => {
            if (!(kp.kode in PENILAI_POLUT)) return h("td", { class: "kk-sel" }, strip());
            const x = penTim[kp.kode], wajib = PENILAI_POLUT[kp.kode];
            return selKomp(x ? [h("span", { class: "kk-kode", text: x.penilai_kode || "—" }), badgeStatus(x.status), x.terisi && x.status !== "final" ? h("small", { class: "muted", text: kemajuanPolut(x) }) : null]
              : wajib ? h("span", { class: "badge dim", text: "Belum ditugaskan" }) : strip(),
              wajib ? `Kelola penilaian tim polut di ${singkat(kp)}` : `Penilai tim polut di ${singkat(kp)} (opsional)`, admin && (() => kelolaPolut(periode, kp, x, timPolut.length, onUbah)));
          }));
      }
      function tampilTim(c) {
        const x = kompTim.map((k) => penTim[k.kode] || {});
        return timPolut.length && (!c || ["tim polut", ...timPolut.flatMap((a) => [a.nama, a.nim]), ...x.flatMap((y) => [y.penilai_nama, y.penilai_kode])].some((t) => String(t || "").toLowerCase().includes(c)))
          && (!fs.saring || x.some((y) => fs.saring === "belum" ? y.status !== "final" : !y.penilai_id));
      }
      function isiTabel() {
        const c = fs.cari.toLowerCase();
        const rows = kel.filter((k) => {
          const a = angBy[k.id] || [];
          const pk = komp.map((kp) => penBy[k.id + "|" + kp.kode]);
          return (!c || ["kelompok " + k.no, k.lokasi, ...a.map((x) => x.nama), ...a.map((x) => x.nim), ...pk.map((p) => p && p.penilai_nama), ...pk.map((p) => p && p.penilai_kode)]
            .some((x) => String(x || "").toLowerCase().includes(c)))
            && (!fs.saring || (fs.saring === "belum" ? pk.some((p) => !p || p.status !== "final") : pk.some((p, i) => komp[i].pengisi === "penilai" && !(p && p.penilai_id))));
        });
        info.textContent = `${rows.length} dari ${kel.length} kelompok`;
        const isi = potong(rows, fs);
        isiUlang(tbody, fs.page === 1 && tampilTim(c) ? barisTim() : null, isi.map((k) => {
          const a = angBy[k.id] || [];
          return h("tr", null,
            h("td", null, admin ? h("button", { type: "button", class: "kk-kel", on: { click: () => kelolaKelompok(periode, k, a, onUbah) } }, h("b", { text: "Kel " + k.no }))
              : h("b", { text: "Kel " + k.no }), k.lokasi ? h("div", { class: "muted small", text: "Lokasi " + k.lokasi }) : null),
            h("td", { class: "small" }, h("details", null, h("summary", { text: `${a.filter((x) => x.status === "aktif").length} mahasiswa` }),
              h("ol", { class: "kk-anggota" }, a.map((x) => h("li", { class: x.status === "mundur" ? "mundur" : "" }, h("span", { text: x.nama }), h("small", { text: x.nim }), adalahPolut(x) ? badgePolut() : null))))),
            komp.map((kp) => sel(k, kp)));
        }));
        isiUlang(pagerBox, pager(rows.length, fs, isiTabel, [10, 20, 50]));
      }
      const wrap = h("div", null,
        h("div", { class: "stats" },
          h("div", { class: "stat" }, h("b", { text: kel.length }), h("span", { text: "Kelompok" })),
          h("div", { class: "stat" }, h("b", { text: ang.filter((a) => a.status === "aktif").length }), h("span", { text: "Mahasiswa aktif" })),
          h("div", { class: "stat" }, h("b", { text: `${n("final")}/${kel.length * komp.length + kompTim.length}` }), h("span", { text: "Penilaian final" })),
          h("div", { class: "stat warn" }, h("b", { text: n("draf") }), h("span", { text: "Draf" })),
          h("div", { class: "stat warn" }, h("b", { text: Math.max(0, belumTugas) }), h("span", { text: "Penilai belum ditugaskan" }))),
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", placeholder: "Cari kelompok, lokasi, mahasiswa, dosen…", value: fs.cari, on: { input: (e) => { fs.cari = e.target.value; fs.page = 1; isiTabel(); } } }),
          h("select", { class: "input", on: { change: (e) => { fs.saring = e.target.value; fs.page = 1; isiTabel(); } } },
            [["", "Semua kelompok"], ["belum", "Ada penilaian belum final"], ["tugas", "Ada penilai belum ditugaskan"]].map(([k, v]) => h("option", { value: k, text: v, selected: fs.saring === k }))),
          info),
        admin && kel.length ? h("p", { class: "muted small", style: { margin: "-4px 0 8px" },
          text: "Klik “Kel …” untuk mengubah anggota (tambah, pindah, tukar, keluarkan) atau memilih tim polut tanpa unggah ulang CSV; klik sel komponen untuk penugasan penilai." }) : null,
        timPolut.length && timPolut.length < kel.length ? h("div", { class: "notice warn", text: `Belum punya tim polut: Kelompok ${kel.filter((k) => !polutKel[k.id]).map((k) => k.no).join(", ")}. Seluruh anggotanya dinilai dosen Shift 1 kelompok.` }) : null,
        kel.length ? h("div", { class: "table-wrap" }, h("table", { class: "data kk-progres kk-rapat" },
          h("thead", null, h("tr", null, h("th", { text: "Kelompok" }), h("th", { text: "Anggota" }), komp.map((k) => h("th", { title: k.nama, text: `${singkat(k)} · ${Number(k.bobot)}%` })))),
          tbody)) : h("div", { class: "empty", text: admin ? "Belum ada kelompok. Unggah daftar kelompok lewat tab “Upload kelompok (CSV)”." : "Belum ada kelompok pada periode ini." }),
        kel.length ? pagerBox : null);
      if (kel.length) isiTabel();
      return wrap;
    }

    /* ================================================================ ADMIN */
    async function viewAdmin() {
      const { isAdmin, lvl } = F();
      if (!isAdmin) return halamanError("Tidak diizinkan", "Halaman ini khusus admin Kemah Kerja.");
      memuat();
      const periode = await daftarPeriode(true);
      const aktif = periodeAktif(periode);
      const fa = stK("admin", { tab: "kelompok" });
      const muatUlang = () => viewAdmin();
      if (!aktif) {
        return tampil(kepala("Kemah Kerja · Admin", "Kelola Kemah Kerja", "Belum ada periode."),
          h("button", { class: "btn btn-primary", type: "button", text: "+ Periode baru", on: { click: () => periodeBaru(null) } }));
      }
      const [komp, jadwal] = await Promise.all([komponenPeriode(aktif.id), MON.ambilJadwal(aktif.id).catch(() => null)]);   // jadwal hanya keterangan: gagal dibaca tidak menutup halaman ini
      const panel = {
        kelompok: h("div"), upload: h("div"), penilai: h("div"), lokasi: h("div"), nilai: h("div"), komponen: h("div"),
      };
      const label = { kelompok: "Kelompok & progres", upload: "Upload kelompok (CSV)", penilai: "Atur penilai", lokasi: "Lokasi (peta)",
        nilai: "Impor nilai (Tes Awal)", komponen: "Komponen & rubrik" };
      const dimuat = {};
      async function buka(k) {
        fa.tab = k;
        $$(".tabs button").forEach((b) => { const on = b.dataset.k === k; b.classList.toggle("active", on); b.setAttribute("aria-selected", String(on)); });
        Object.entries(panel).forEach(([x, el]) => { el.hidden = x !== k; });
        if (dimuat[k]) return;
        dimuat[k] = true;
        isiUlang(panel[k], h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
        try {
          if (k === "kelompok") isiUlang(panel[k], await matriksProgres(aktif, komp, true, muatUlang));
          if (k === "upload") isiUlang(panel[k], panelUpload(aktif, komp, muatUlang));
          if (k === "penilai") isiUlang(panel[k], await panelPenilai(aktif, komp, muatUlang));
          if (k === "lokasi") isiUlang(panel[k], await panelLokasi(aktif, muatUlang));
          if (k === "nilai") isiUlang(panel[k], panelImporNilai(aktif, komp, muatUlang));
          if (k === "komponen") isiUlang(panel[k], await panelKomponen(aktif, komp));
        } catch (e) { isiUlang(panel[k], h("div", { class: "notice bad", text: pesanError(e) })); }
      }
      const tabs = h("div", { class: "tabs", role: "tablist" }, Object.entries(label).map(([k, l]) =>
        h("button", { type: "button", role: "tab", dataset: { k }, on: { click: () => buka(k) } }, l)));
      const tutupSemua = komp.every((k) => !k.dibuka);
      const total = Number(komp.reduce((a, k) => a + Number(k.bobot), 0).toFixed(3));
      tampil(
        kepala("Kemah Kerja · Admin", "Kelola Kemah Kerja",
          lvl === "superadmin" ? "Anda membuka mode admin sebagai superadmin (akses penuh)." : "Kelompok, penilai, lokasi, dan nilai Tes Awal — tanpa menyentuh spreadsheet.",
          h("div", { class: "actions" }, pilihPeriode(periode, aktif, viewAdmin),
            h("button", { class: "btn btn-outline", type: "button", text: "+ Periode baru", on: { click: () => periodeBaru(aktif) } }),
            aktif.dikunci ? h("button", { class: "btn btn-danger", type: "button", text: "Buka kunci periode", on: { click: () => kunciPeriode(aktif, false) } })
              : h("button", { class: "btn btn-outline", type: "button", text: "Kunci periode", on: { click: () => kunciPeriode(aktif, true) } }))),
        h("div", { class: "card kk-periode" },
          h("dl", { class: "kv" },
            h("dt", { text: "Periode" }), h("dd", null, aktif.nama, " ", h("span", { class: "badge " + (aktif.dikunci ? "dim" : aktif.status === "berjalan" ? "ok" : ""), text: aktif.dikunci ? "Dikunci" : STATUS_PERIODE[aktif.status] })),
            h("dt", { text: "Tanggal" }), h("dd", { text: aktif.tanggal_mulai ? `${tgl(aktif.tanggal_mulai)} – ${tgl(aktif.tanggal_selesai)}` : "—" }),
            h("dt", { text: "Jadwal shift" }), h("dd", { text: !jadwal ? "Tidak dapat dibaca. Muat ulang halaman." : jadwal.length ? MON.teksJadwal(jadwal) : "Belum diatur (diperlukan untuk Monitoring Progress dan presensi)" }),
            h("dt", { text: "Komponen" }), h("dd", { text: komp.map((k) => `${singkat(k)} ${Number(k.bobot)}%`).join(" · ") + (total !== 100 ? `  (total ${total}% — periksa!)` : "") })),
          h("div", { class: "actions", style: { marginTop: "12px" } },
            h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Ubah keterangan periode", on: { click: () => ubahPeriode(aktif) } }),
            aktif.dikunci || !jadwal ? null : h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Atur jadwal shift", on: { click: () => MON.aturJadwal(aktif, viewAdmin) } }))),
        aktif.dikunci ? h("div", { class: "notice info", text: "Periode dikunci: semua data dan nilai beku. Buka kunci (dengan alasan) bila perlu koreksi." }) : null,
        !aktif.dikunci && tutupSemua ? h("div", { class: "notice warn", text: "Semua komponen masih tertutup: dosen sudah melihat kartu kelompoknya (bertanda “Belum dibuka”) tetapi belum bisa mengisi nilai. Buka komponen di tab “Komponen & rubrik”." }) : null,
        aktif.catatan ? h("div", { class: "notice warn", style: { whiteSpace: "pre-wrap" }, text: aktif.catatan }) : null,
        tabs, Object.values(panel));
      buka(fa.tab);
    }

    async function periodeBaru(dari) {
      const fKode = h("input", { class: "input", placeholder: "2026/2027", value: "" });
      const fNama = h("input", { class: "input", placeholder: "Kemah Kerja 2026/2027" });
      const fMulai = h("input", { class: "input", type: "date" }), fSelesai = h("input", { class: "input", type: "date" });
      fKode.addEventListener("input", () => { if (!fNama.dataset.ubah) fNama.value = fKode.value ? "Kemah Kerja " + fKode.value : ""; });
      fNama.addEventListener("input", () => { fNama.dataset.ubah = "1"; });
      const ok = await formDialog("Periode Kemah Kerja baru",
        dari ? `Komponen, bobot, dan rubrik disalin dari ${dari.nama}. Semua komponen dimulai tertutup.` : "Komponen & rubrik disalin dari periode terbaru.",
        [["Kode tahun ajaran", fKode], ["Nama periode", fNama], ["Tanggal mulai", fMulai], ["Tanggal selesai", fSelesai]], "Buat periode",
        () => /^\d{4}\/\d{4}$/.test(fKode.value.trim()) && fNama.value.trim() ? true : (toast("Isi kode (mis. 2026/2027) dan nama.", "bad"), false));
      if (!ok) return;
      try {
        const id = await q(SP().rpc("kk_buat_periode", { p_kode: fKode.value.trim(), p_nama: fNama.value.trim(), p_salin_dari: dari ? dari.id : null,
          p_tanggal_mulai: fMulai.value || null, p_tanggal_selesai: fSelesai.value || null }));
        simpanPeriode(id); toast("Periode dibuat.", "ok"); state.admin = { tab: "upload" }; viewAdmin();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function ubahPeriode(p) {
      const fNama = h("input", { class: "input", value: p.nama });
      const fStatus = h("select", { class: "input" }, Object.entries(STATUS_PERIODE).map(([k, v]) => h("option", { value: k, text: v, selected: p.status === k })));
      const fMulai = h("input", { class: "input", type: "date", value: p.tanggal_mulai || "" }), fSelesai = h("input", { class: "input", type: "date", value: p.tanggal_selesai || "" });
      const ok = await formDialog("Keterangan periode", null, [["Nama", fNama], ["Status", fStatus], ["Tanggal mulai", fMulai], ["Tanggal selesai", fSelesai]], "Simpan");
      if (!ok) return;
      try {
        await q(SP().from("kk_periode").update({ nama: fNama.value.trim() || p.nama, status: fStatus.value, tanggal_mulai: fMulai.value || null, tanggal_selesai: fSelesai.value || null }).eq("id", p.id));
        toast("Periode diperbarui.", "ok"); viewAdmin();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function kunciPeriode(p, kunci) {
      if (kunci) {
        const pen = await q(SP().from("v_kk_penilaian").select("*").eq("periode_id", p.id));
        const belum = pen.filter((x) => !x.polut).concat(Object.values(ringkasPolut(pen))).filter((x) => x.status !== "final").length;
        const ok = await dialog({ title: "Kunci periode?", ok: "Kunci periode",
          body: `${belum ? `Masih ada ${belum} penilaian yang belum final. ` : ""}Setelah dikunci, kelompok, penugasan, dan nilai ${p.nama} tidak dapat diubah.` });
        if (!ok) return;
      }
      const alasan = kunci ? null : await dialog({ title: "Buka kunci periode?", body: `Data ${p.nama} akan dapat diubah lagi.`, ok: "Buka kunci", danger: true,
        input: { label: "Alasan (wajib, tercatat)", required: true } });
      if (!kunci && !alasan) return;
      try { await q(SP().rpc("kk_kunci_periode", { p_periode_id: p.id, p_kunci: kunci, p_alasan: alasan })); toast(kunci ? "Periode dikunci." : "Kunci periode dibuka.", "ok"); viewAdmin(); }
      catch (e) { toast(pesanError(e), "bad"); }
    }

    /** Dialog berisi formulir. validasi() → true untuk menutup. */
    function formDialog(judul, teks, fields, ok = "Simpan", validasi = () => true) {
      const dlg = $("#dialog");
      return new Promise((resolve) => {
        const btnOk = h("button", { class: "btn btn-primary", type: "button", text: ok });
        const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
        isiUlang(dlg, h("div", { class: "dlg-body" }, h("h2", { text: judul }), teks ? h("p", { class: "muted", text: teks }) : null,
          h("div", { class: "form-grid" }, fields.map(([l, el, span]) => h("div", { class: "field" + (span ? " span-all" : "") }, h("label", { text: l }), el)))),
          h("div", { class: "dlg-foot" }, btnNo, btnOk));
        btnNo.onclick = () => { dlg.close(); resolve(false); };
        btnOk.onclick = () => { if (validasi()) { dlg.close(); resolve(true); } };
        dlg.oncancel = () => resolve(false);
        dlg.showModal();
        (fields[0] && fields[0][1] || btnOk).focus();
      });
    }

    /** Pilihan dosen untuk dialog penugasan; `kosong` = teks pilihan tanpa dosen. */
    const pilihDosen = (dosen, pilih, kosong, disabled) => h("select", { class: "input", disabled, "aria-label": "Dosen penilai" }, h("option", { value: "", text: kosong }),
      dosen.filter((d) => d.status !== "Nonaktif" || d.orang_id === pilih).map((d) => h("option", { value: d.orang_id, text: `${d.kode_dosen || "—"} · ${d.nama_gelar}`, selected: d.orang_id === pilih })));

    /** Menyimpan penugasan (RPC kk_atur_penilai). Draf tim polut di Studio yang akan ikut hilang ditanyakan dulu. */
    async function simpanPenugasan(periode, data) {
      const kirim = (d) => q(SP().rpc("kk_atur_penilai", { p_periode_id: periode.id, p_data: d }));
      const res = await kirim(data), galat = [...(res.galat || [])];
      let n = res.diubah;
      for (const t of res.konfirmasi || []) {
        if (!(await dialog({ title: "Kosongkan penilai tim polut?", body: t.pesan, ok: "Hapus draf dan kosongkan", danger: true }))) continue;
        const r = await kirim([{ tim_polut: true, komponen_id: t.komponen_id, penilai_id: null, hapus_nilai: true }]);
        n += r.diubah; galat.push(...(r.galat || []));
      }
      if (galat.length) toast(galat.map((g) => g.pesan).join(" "), "bad");
      if (n || !(galat.length || (res.konfirmasi || []).length)) toast(`${n} penugasan disimpan.`, "ok");
    }

    /** Dialog admin untuk satu sel baris Tim Polut: satu dosen untuk semua kelompok, kemajuannya, dan pintu ke formulirnya. x = ringkasPolut()[kode]. */
    async function kelolaPolut(periode, kp, x, jumlah, onUbah) {
      const dosen = await api.dosenList(), dlg = $("#dialog"), wajib = PENILAI_POLUT[kp.kode], nama = singkat(kp), final = !!x && x.terkirim > 0;
      const awal = (x && x.penilai_id) || "";
      const fPenilai = pilihDosen(dosen, awal, wajib ? "— pilih dosen —" : "— tidak ada (cukup dosen kelompok) —", periode.dikunci || final);
      const tombol = (kelas, teks, klik) => h("button", { class: "btn " + kelas, type: "button", text: teks, on: { click: klik } });
      async function simpan() {
        dlg.close();
        if (fPenilai.value === awal) return;
        try { await simpanPenugasan(periode, [{ tim_polut: true, komponen_id: kp.id, penilai_id: fPenilai.value || null }]); } catch (e) { toast(pesanError(e), "bad"); }
        onUbah && onUbah();
      }
      isiUlang(dlg,
        h("div", { class: "dlg-body" }, h("h2", { text: `${nama} · Tim Polut` }),
          h("p", { class: "muted small", text: `${jumlah} mahasiswa, satu utusan dari setiap kelompok. ` + (wajib ? `Di ${nama} mereka dinilai satu dosen, terpisah dari kelompoknya.`
            : `Opsional: bila dosennya dipilih, ia menilai tim polut di samping dosen kelompoknya, dan nilai ${nama} mereka menjadi rata-rata keduanya. Nilai akhir mereka baru lengkap setelah kedua penilai mengirim.`) }),
          x ? h("p", null, badgeStatus(x.status), " ", h("span", { class: "muted small", text: kemajuanPolut(x) })) : null,
          h("div", { class: "field" }, h("label", { text: "Penilai seluruh tim polut" }), fPenilai),
          final ? h("p", { class: "muted small", text: "Ada nilai yang sudah terkirim. Buka kunci dulu di formulirnya untuk mengganti penilai." }) : null),
        h("div", { class: "dlg-foot", style: { flexWrap: "wrap" } }, tombol("btn-outline", "Tutup", () => dlg.close()),
          x ? tombol("btn-outline", periode.dikunci || x.status === "final" ? "Lihat nilai" : "Isi nilai (admin)", () => { dlg.close(); location.hash = tautanPolut(periode.id, kp.kode, null, true); }) : null,
          periode.dikunci || final ? null : tombol("btn-primary", "Simpan", simpan)));
      dlg.oncancel = null;
      dlg.showModal();
    }

    async function kelolaPenilaian(periode, kel, kp, p, onUbah) {
      const dosen = await api.dosenList();
      const fPenilai = kp.pengisi === "penilai" ? pilihDosen(dosen, p && p.penilai_id, "— pilih dosen —", periode.dikunci || !!(p && p.dikunci)) : null;
      const fTgl = h("input", { class: "input", type: "date", value: (p && p.tanggal) || "", disabled: periode.dikunci || (p && p.dikunci) });
      const dlg = $("#dialog");
      const tutup = () => dlg.close();
      async function simpan() {
        try {
          const data = { tanggal: fTgl.value || null };
          if (fPenilai) data.penilai_id = fPenilai.value || null;
          if (p) await q(SP().from("kk_penilaian").update(data).eq("id", p.id));
          else await q(SP().from("kk_penilaian").insert({ kelompok_id: kel.id, komponen_id: kp.id, ...data }));
          tutup(); toast("Penugasan disimpan.", "ok"); onUbah && onUbah();
        } catch (e) { toast(pesanError(e), "bad"); }
      }
      async function isiNilai() {
        try {
          let id = p && p.id;
          if (!id) id = (await q(SP().from("kk_penilaian").insert({ kelompok_id: kel.id, komponen_id: kp.id, penilai_id: fPenilai ? (fPenilai.value || null) : null }).select("id")))[0].id;
          tutup(); location.hash = KR(`/nilai/${id}`);
        } catch (e) { toast(pesanError(e), "bad"); }
      }
      async function bukaKunci() {
        tutup();
        const alasan = await dialog({ title: "Buka kunci nilai?", body: `${kp.nama} Kelompok ${kel.no}`, ok: "Buka kunci", danger: true, input: { label: "Alasan (wajib, tercatat)", required: true } });
        if (!alasan) return;
        try { await q(SP().rpc("kk_buka_kunci", { p_penilaian_id: p.id, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); onUbah && onUbah(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      async function hapus() {
        tutup();
        const ok = await dialog({ title: "Hapus penugasan?", body: `Penugasan ${kp.nama} Kelompok ${kel.no} dihapus (hanya bila belum ada nilai).`, ok: "Hapus", danger: true });
        if (!ok) return;
        try { await q(SP().from("kk_penilaian").delete().eq("id", p.id)); toast("Penugasan dihapus.", "ok"); onUbah && onUbah(); }
        catch (e) { toast(/foreign key|kk_nilai/.test(pesanError(e)) ? "Tidak bisa dihapus: sudah ada nilai." : pesanError(e), "bad"); }
      }
      const kunci = periode.dikunci;
      isiUlang(dlg, 
        h("div", { class: "dlg-body" }, h("h2", { text: `${kp.nama} · Kelompok ${kel.no}` }),
          p ? h("p", null, badgeStatus(p.status), " ", h("span", { class: "muted small", text: `${p.jumlah_terisi}/${p.jumlah_anggota * p.jumlah_butir} skor terisi` + (p.sumber !== "sipintas" ? ` · sumber: ${p.sumber}` : "") })) : null,
          kp.pengisi === "admin" ? h("p", { class: "muted small", text: "Komponen ini diisi admin (mis. impor nilai Tes Awal per NIM)." }) : null,
          h("div", { class: "form-grid" },
            fPenilai ? h("div", { class: "field span-all" }, h("label", { text: kp.peran_penilai || "Penilai" }), fPenilai) : null,
            h("div", { class: "field" }, h("label", { text: "Tanggal penilaian" }), fTgl)),
          p && p.dikunci ? h("p", { class: "muted small", text: "Nilai sudah final; buka kunci dulu untuk mengganti penilai." }) : null,
          p && p.catatan ? h("div", { class: "note-box small", text: p.catatan }) : null),
        h("div", { class: "dlg-foot", style: { flexWrap: "wrap" } },
          p && !kunci && p.status === "belum" ? h("button", { class: "btn btn-danger", type: "button", style: { marginRight: "auto" }, text: "Hapus", on: { click: hapus } }) : null,
          h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: tutup } }),
          p && p.dikunci && !kunci ? h("button", { class: "btn btn-outline", type: "button", text: "Buka kunci", on: { click: bukaKunci } }) : null,
          !kunci || p ? h("button", { class: "btn btn-outline", type: "button", text: p && (p.dikunci || kunci) ? "Lihat nilai" : "Isi nilai (admin)", on: { click: isiNilai } }) : null,
          !kunci && !(p && p.dikunci) ? h("button", { class: "btn btn-primary", type: "button", text: "Simpan", on: { click: simpan } }) : null));
      dlg.oncancel = null;
      dlg.showModal();
    }

    /**
     * Dialog kelompok (admin): lokasi & catatan disimpan dengan tombol; anggota dikelola langsung lewat
     * RPC kk_kelola_anggota (tambah, ubah, pindah, tukar, keluarkan) — tanpa unggah ulang CSV satu angkatan.
     */
    async function kelolaKelompok(periode, kel, anggotaAwal, onUbah) {
      const dlg = $("#dialog");
      const off = periode.dikunci;
      const pakaiPeta = !!periode.lokasi_set_id;
      let berubah = false;
      const fLok = h("input", { class: "input", value: kel.lokasi || "", disabled: off || pakaiPeta, "aria-label": "Lokasi",
        title: pakaiPeta ? "Lokasi diatur di tab “Lokasi (peta)”" : "" });
      const fCat = h("textarea", { class: "input", rows: 2, value: kel.catatan || "", disabled: off, "aria-label": "Catatan admin" });
      let dasar = { l: kel.lokasi || "", c: kel.catatan || "" };
      const ubahData = () => (!pakaiPeta && fLok.value.trim() !== dasar.l) || fCat.value.trim() !== dasar.c;
      async function simpan(e) {
        const btn = e && e.currentTarget; if (btn) btn.disabled = true;
        try {
          const data = pakaiPeta ? { catatan: fCat.value.trim() || null } : { lokasi: fLok.value.trim() || null, catatan: fCat.value.trim() || null };
          await q(SP().from("kk_kelompok").update(data).eq("id", kel.id));
          Object.assign(kel, data); dasar = { l: kel.lokasi || "", c: kel.catatan || "" }; berubah = true;
          tutupPaksa = false; btnTutup.textContent = "Tutup";
          toast(`Data kelompok ${kel.no} diperbarui.`, "ok");
        } catch (err) { toast(pesanError(err), "bad"); }
        if (btn) btn.disabled = false;
      }

      /* ---------- anggota: setiap aksi langsung tersimpan lewat RPC kk_kelola_anggota ---------- */
      let anggota = anggotaAwal || [], lain = [], dibuka = null;
      const tbody = h("tbody"), pesanBox = h("div");
      async function muatAnggota() {
        const semua = await q(SP().from("v_kk_anggota").select("*")
          .eq("periode_id", periode.id).order("kelompok_no").order("urutan"));
        anggota = semua.filter((a) => a.kelompok_id === kel.id);
        lain = semua.filter((a) => a.kelompok_id !== kel.id && !a.ada_nilai);
        isiAnggota();
      }
      /** Mengganti tim polut mengubah siapa yang menilainya; draf skor yang tidak berlaku lagi baru dihapus setelah disetujui. */
      async function pilihPolut(a, polut, hapus = false) {
        tbody.querySelectorAll("input, button, select").forEach((el) => { el.disabled = true; });
        try {
          const r = await q(SP().rpc("kk_kelola_anggota", { p_kelompok_id: kel.id, p_aksi: "polut", p_data: { mahasiswa_id: a.mahasiswa_id, polut, hapus_nilai: hapus } }));
          if (r.perlu_konfirmasi) {
            const batal = () => { isiUlang(pesanBox); isiAnggota(); };
            isiUlang(pesanBox, h("div", { class: "notice warn kk-tanya" }, h("span", { text: r.pesan }),
              h("div", { class: "actions" }, h("button", { class: "btn btn-sm btn-danger", type: "button", text: "Hapus draf dan ganti", on: { click: () => pilihPolut(a, polut, true) } }),
                h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Batal", on: { click: batal } }))));
            pesanBox.querySelector(".btn-outline").focus();
            return;
          }
          berubah = true;
          toast(r.pesan, "ok");
          isiUlang(pesanBox, r.peringatan.length ? h("div", { class: "notice warn", text: r.peringatan.map((w) => w.pesan).join(" ") }) : null);
          await muatAnggota();
        } catch (e) { toast(pesanError(e), "bad"); isiAnggota(); }
      }
      async function aksi(nama, data, tombol) {
        if (tombol) tombol.disabled = true;
        try {
          const r = await q(SP().rpc("kk_kelola_anggota", { p_kelompok_id: kel.id, p_aksi: nama, p_data: data }));
          berubah = true;
          toast(r.pesan, "ok");
          isiUlang(pesanBox, (r.peringatan || []).length ? h("div", { class: "notice warn", text: r.peringatan.map((w) => w.pesan).join(" ") }) : null);
          if (nama !== "ubah") dibuka = null;
          await muatAnggota();
          return true;
        } catch (e) { toast(pesanError(e), "bad"); if (tombol) tombol.disabled = false; return false; }
      }
      function barisEdit(a) {
        const fKet = h("input", { class: "input", value: a.catatan || "", placeholder: "mis. izin sakit 2 hari", maxlength: 300, "aria-label": "Keterangan " + a.nim });
        const simpanKet = h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Simpan keterangan", on: { click: (e) =>
          aksi("ubah", { mahasiswa_id: a.mahasiswa_id, keterangan: fKet.value.trim() }, e.currentTarget) } });
        const fNama = h("input", { class: "input", value: a.nama || "", "aria-label": "Nama " + a.nim });
        const fEmail = h("input", { class: "input", type: "email", value: a.email || "", placeholder: "email (opsional)", "aria-label": "Email " + a.nim });
        const simpanData = h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Simpan data", on: { click: (e) => {
          if (!fNama.value.trim()) return toast("Nama tidak boleh kosong.", "bad");
          aksi("ubah", { mahasiswa_id: a.mahasiswa_id, nama: fNama.value.trim(), email: fEmail.value.trim() }, e.currentTarget);
        } } });
        const fKel = h("input", { class: "input", type: "number", min: "1", max: "999", placeholder: "No.", "aria-label": "Pindah ke kelompok" });
        const pindah = h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Pindahkan", on: { click: (e) => {
          if (!/^\d{1,3}$/.test(fKel.value.trim()) || +fKel.value === 0) return toast("Isi nomor kelompok tujuan.", "bad");
          aksi("pindah", { mahasiswa_id: a.mahasiswa_id, kelompok: fKel.value.trim() }, e.currentTarget);
        } } });
        const perKel = {};
        lain.forEach((x) => { (perKel[x.kelompok_no] ||= []).push(x); });
        const fTukar = h("select", { class: "input", "aria-label": "Tukar dengan" },
          h("option", { value: "", text: lain.length ? "— pilih mahasiswa kelompok lain —" : "— tidak ada mahasiswa yang dapat ditukar —" }),
          Object.keys(perKel).sort((x, y) => x - y).map((no) => h("optgroup", { label: "Kelompok " + no },
            perKel[no].map((x) => h("option", { value: x.mahasiswa_id, text: `${x.nim} · ${x.nama}` })))));
        const tukar = h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Tukar", on: { click: (e) => {
          if (!fTukar.value) return toast("Pilih mahasiswa yang akan ditukar.", "bad");
          aksi("tukar", { mahasiswa_id: a.mahasiswa_id, dengan: fTukar.value }, e.currentTarget);
        } } });
        [[fKet, simpanKet], [fKel, pindah]].forEach(([f, b]) => f.addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); b.click(); } }));
        return h("tr", { class: "prgg-edit" }, h("td", { colspan: 6 },
          h("div", { class: "prgg-edit-isi" },
            adalahPolut(a) ? h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Tim polut" }),
              h("div", { class: "prgg-edit-baris" }, h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Lepas dari tim polut", on: { click: () => pilihPolut(a, false) } }),
                h("span", { class: "muted small", text: "Untuk mengganti orangnya, cukup pilih anggota lain di kolom Polut." }))) : null,
            h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Keterangan" }), h("div", { class: "prgg-edit-baris" }, fKet, simpanKet)),
            a.data_kk ? h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Data mahasiswa" }),
              h("div", { class: "prgg-edit-baris" }, fNama, fEmail, simpanData))
              : h("p", { class: "muted small", text: "Nama & email berasal dari data induk MyDTGD (diubah oleh superadmin). Untuk NIM yang salah: keluarkan, lalu tambahkan NIM yang benar." }),
            a.ada_nilai ? h("p", { class: "muted small", text: "Sudah punya nilai di kelompok ini — tidak bisa dipindah atau ditukar. Ubah status menjadi “mundur” bila perlu." })
              : [h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Pindah ke kelompok lain" }),
                  h("div", { class: "prgg-edit-baris" }, fKel, pindah, h("span", { class: "muted small", text: "Nomor yang belum ada akan dibuat sebagai kelompok baru." }))),
                h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Tukar dengan mahasiswa kelompok lain" }),
                  h("div", { class: "prgg-edit-baris" }, fTukar, tukar))])));
      }
      function isiAnggota() {
        isiUlang(tbody, anggota.length ? anggota.flatMap((a, i) => {
          const sStatus = h("select", { class: "input", disabled: off, style: { height: "34px", width: "104px" }, "aria-label": "Status " + a.nim,
            on: { change: (e) => aksi("ubah", { mahasiswa_id: a.mahasiswa_id, status: e.target.value }, e.target) } },
            [["aktif", "Aktif"], ["mundur", "Mundur"]].map(([k, v]) => h("option", { value: k, text: v, selected: a.status === k })));
          let tahap = 0;
          const keluar = h("button", { class: "btn btn-sm btn-ghost prgg-keluar", type: "button", text: "Keluarkan", disabled: off || a.ada_nilai,
            "aria-label": "Keluarkan " + a.nim,
            title: a.ada_nilai ? "Sudah punya nilai — ubah status menjadi mundur" : "Keluarkan dari kelompok (data mahasiswa tetap ada)",
            on: { click: (e) => {
              if (!tahap) { tahap = 1; e.currentTarget.textContent = "Yakin keluarkan?"; e.currentTarget.classList.add("btn-danger");
                const b = e.currentTarget; setTimeout(() => { if (b.isConnected) { tahap = 0; b.textContent = "Keluarkan"; b.classList.remove("btn-danger"); } }, 4000); return; }
              aksi("keluarkan", { mahasiswa_id: a.mahasiswa_id }, e.currentTarget);
            } } });
          const ubah = h("button", { class: "btn btn-sm btn-ghost", type: "button", text: dibuka === a.mahasiswa_id ? "Tutup" : "Ubah", disabled: off,
            "aria-label": (dibuka === a.mahasiswa_id ? "Tutup " : "Ubah ") + a.nim,
            "aria-expanded": String(dibuka === a.mahasiswa_id), on: { click: () => { dibuka = dibuka === a.mahasiswa_id ? null : a.mahasiswa_id; isiAnggota(); } } });
          const baris = h("tr", { class: a.status === "mundur" ? "mundur" : "" },
            h("td", { class: "muted", text: i + 1 }), h("td", { class: "nowrap small", text: a.nim }),
            h("td", null, h("div", { text: a.nama }), a.email ? h("small", { class: "muted", text: a.email }) : null,
              a.catatan ? h("small", { class: "muted", text: "Ket.: " + a.catatan }) : null,
              a.ada_nilai ? h("span", { class: "badge dim kk-mini", text: "bernilai" }) : null),
            h("td", { class: "kk-pilih-polut" }, h("input", { type: "radio", name: "polut", checked: adalahPolut(a), disabled: off || a.status !== "aktif", "aria-label": "Tim polut " + a.nim,
              title: "Jadikan tim polut kelompok ini", on: { change: () => pilihPolut(a, true) } })),
            h("td", null, sStatus),
            h("td", { class: "nowrap" }, off ? null : [ubah, keluar]));
          return dibuka === a.mahasiswa_id && !off ? [baris, barisEdit(a)] : [baris];
        }) : [h("tr", null, h("td", { colspan: 6, class: "muted", text: "Belum ada anggota." }))]);
      }
      const tNim = h("input", { class: "input", placeholder: "23/521212/TK/57490", "aria-label": "NIM anggota baru" });
      const tNama = h("input", { class: "input", placeholder: "Nama (wajib bila NIM belum terdaftar)", "aria-label": "Nama anggota baru" });
      const tEmail = h("input", { class: "input", type: "email", placeholder: "Email (opsional)", "aria-label": "Email anggota baru" });
      const tBtn = h("button", { class: "btn btn-sm btn-primary", type: "button", text: "+ Tambah", on: { click: async (e) => {
        if (!tNim.value.trim()) return toast("Isi NIM mahasiswa.", "bad");
        if (await aksi("tambah", { nim: tNim.value.trim(), nama: tNama.value.trim(), email: tEmail.value.trim() }, e.currentTarget)) {
          tNim.value = tNama.value = tEmail.value = ""; tBtn.disabled = false; tNim.focus();
        }
      } } });
      [tNim, tNama, tEmail].forEach((el) => el.addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); tBtn.click(); } }));

      let tutupPaksa = false;
      const btnTutup = h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => {
        if (!off && ubahData() && !tutupPaksa) {
          tutupPaksa = true; btnTutup.textContent = "Tutup tanpa menyimpan";
          return toast("Lokasi/catatan belum disimpan. Klik “Simpan data kelompok”, atau klik sekali lagi untuk menutup tanpa menyimpan.");
        }
        dlg.close();
      } } });
      async function hapus() {
        const adaNilai = anggota.some((a) => a.ada_nilai);
        if (adaNilai) return toast(`Kelompok ${kel.no} sudah punya nilai; tidak bisa dihapus.`, "bad");
        berubah = false; dlg.close();
        const ok = await dialog({ title: `Hapus Kelompok ${kel.no}?`, ok: "Hapus kelompok", danger: true,
          body: `Kelompok ${kel.no} (${anggota.length} anggota) beserta penugasan penilainya dihapus dari ${periode.nama}. Data mahasiswa tetap ada; tindakan tercatat di log audit.` });
        if (ok) {
          try {
            const r = await q(SP().rpc("kk_hapus_kelompok", { p_kelompok_id: kel.id }));
            toast(`Kelompok ${r.kelompok} dihapus (${r.anggota} anggota dilepas).`, "ok");
          } catch (e) { toast(pesanError(e), "bad"); }
        }
        onUbah && onUbah();
      }
      dlg.classList.add("wide");
      dlg.addEventListener("close", () => { dlg.classList.remove("wide"); if (berubah && onUbah) onUbah(); }, { once: true });
      isiUlang(dlg,
        h("div", { class: "dlg-body" }, h("h2", { text: `Kelompok ${kel.no}` }),
          h("p", { class: "muted small", text: `${periode.nama}${off ? " · periode dikunci (hanya-baca)" : ""}` }),
          h("div", { class: "form-grid" }, h("div", { class: "field" }, h("label", { text: "Lokasi" }), fLok,
              pakaiPeta ? h("span", { class: "hint", text: "Diatur di tab “Lokasi (peta)”." }) : null),
            h("div", { class: "field span-all" }, h("label", { text: "Catatan admin" }), fCat)),
          off ? null : h("div", { class: "actions end", style: { marginTop: "10px" } },
            h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Simpan data kelompok", on: { click: simpan } })),
          h("h3", { class: "prgg-sub", text: "Anggota" }),
          h("p", { class: "muted small", style: { margin: "0 0 8px" }, text: off ? "Periode dikunci." :
            "Perubahan anggota langsung tersimpan (tanpa unggah ulang CSV). Mahasiswa “mundur” tidak dinilai; yang sudah bernilai tidak bisa dipindah, ditukar, atau dikeluarkan. Polut = utusan kelompok di tim poligon utama, yang di Shift 1 dinilai penilai tim polut." }),
          pesanBox,
          h("div", { class: "table-wrap" }, h("table", { class: "data prgg-anggota" },
            h("thead", null, h("tr", null, ["#", "NIM", "Nama", "Polut", "Status", ""].map((t) => h("th", { text: t })))), tbody)),
          off ? null : h("div", { class: "prgg-tambah" }, h("b", { class: "small", text: "Tambah anggota" }),
            h("div", { class: "prgg-edit-baris" }, tNim, tNama, tEmail, tBtn),
            h("p", { class: "muted small", style: { margin: "4px 0 0" }, text: "Mahasiswa yang sudah terdaftar cukup NIM-nya. Bila ia anggota kelompok lain di periode ini (dan belum bernilai), ia dipindah ke kelompok ini." }))),
        h("div", { class: "dlg-foot" },
          off ? null : h("button", { class: "btn btn-danger", type: "button", style: { marginRight: "auto" }, text: "Hapus kelompok", on: { click: hapus } }),
          btnTutup));
      dlg.oncancel = (e) => { if (!off && ubahData() && !tutupPaksa) { e.preventDefault(); btnTutup.click(); } };
      isiAnggota();
      dlg.showModal();
      try { await muatAnggota(); } catch (e) { isiUlang(tbody, h("tr", null, h("td", { colspan: 6, class: "muted", text: pesanError(e) }))); }
    }

    /* --------------------------------------------------------- CSV */
    /** Urai CSV: pemisah ; , atau tab dideteksi dari baris judul; mendukung tanda kutip & BOM. */
    function uraiCsv(teks) {
      teks = String(teks || "").replace(/^﻿/, "");
      const baris1 = teks.split(/\r?\n/).find((l) => l.trim()) || "";
      const hitung = (ch) => { let n = 0, kutip = false; for (const c of baris1) { if (c === '"') kutip = !kutip; else if (c === ch && !kutip) n++; } return n; };
      const kandidat = [[";", hitung(";")], [",", hitung(",")], ["\t", hitung("\t")]].sort((a, b) => b[1] - a[1]);
      const sep = kandidat[0][1] ? kandidat[0][0] : ",";
      const rows = []; let row = [], sel = "", kutip = false;
      for (let i = 0; i < teks.length; i++) {
        const c = teks[i];
        if (kutip) {
          if (c === '"') { if (teks[i + 1] === '"') { sel += '"'; i++; } else kutip = false; }
          else sel += c;
        } else if (c === '"') kutip = true;
        else if (c === sep) { row.push(sel); sel = ""; }
        else if (c === "\n" || c === "\r") { if (c === "\r" && teks[i + 1] === "\n") i++; row.push(sel); rows.push(row); row = []; sel = ""; }
        else sel += c;
      }
      if (sel !== "" || row.length) { row.push(sel); rows.push(row); }
      return { sep, rows: rows.filter((r) => r.some((x) => String(x).trim() !== "")) };
    }
    const kunciKolom = (s) => String(s || "").toLowerCase().replace(/[\s_\-.()]/g, "");
    function petaKolom(judul) {
      const alias = { kelompok: ["kelompok", "kel", "nokelompok", "kelompokno", "group"], nim: ["nim", "nomorinduk"],
        nama: ["nama", "namamahasiswa", "mahasiswa"], email: ["email", "surel", "emailugm"] };
      const peta = {}, abaikan = [];
      judul.forEach((j, i) => {
        const kk = kunciKolom(j);
        const hit = Object.entries(alias).find(([, al]) => al.includes(kk));
        if (hit && !(hit[0] in peta)) peta[hit[0]] = i; else if (j.trim()) abaikan.push(j.trim());
      });
      return { peta, abaikan };
    }
    function bacaFile(input) {
      return new Promise((resolve, reject) => {
        const f = input.files && input.files[0];
        if (!f) return resolve("");
        if (/\.xlsx?$/i.test(f.name)) return reject(new Error("File Excel belum didukung. Di Excel pilih File → Save As → CSV (Comma/Semicolon delimited)."));
        if (f.size > 2 * 1024 * 1024) return reject(new Error("File terlalu besar (maks. 2 MB)."));
        const r = new FileReader();
        r.onload = () => resolve(String(r.result || ""));
        r.onerror = () => reject(new Error("File tidak dapat dibaca."));
        r.readAsText(f, "utf-8");
      });
    }
    function laporanImpor(res, kunciRingkasan) {
      const ring = res.ringkasan || {};
      return h("div", { class: "kk-laporan" },
        h("div", { class: "notice " + (res.ok ? (res.disimpan ? "ok" : "info") : "bad"),
          text: res.ok ? (res.disimpan ? "Tersimpan ke database." : "Tidak ada galat. Periksa ringkasan lalu klik “Simpan ke database”.")
            : `Ditemukan ${res.galat.length} galat — perbaiki file lalu periksa lagi. Belum ada yang disimpan.` }),
        h("div", { class: "stats" }, kunciRingkasan.filter(([k]) => ring[k] !== undefined).map(([k, l]) => h("div", { class: "stat" }, h("b", { text: ring[k] }), h("span", { text: l })))),
        res.galat.length ? h("div", { class: "card" }, h("h2", { text: `Galat (${res.galat.length})` }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" }, h("thead", null, h("tr", null, h("th", { text: "Baris" }), h("th", { text: "Masalah" }))),
            h("tbody", null, res.galat.map((g) => h("tr", null, h("td", { class: "num", text: g.baris ?? "—" }), h("td", { text: g.pesan }))))))) : null,
        (res.polut || []).length ? h("div", { class: "card" }, h("h2", { text: `Tim polut (${res.polut.length})` }),
          h("p", { class: "muted small", text: `Orang pertama setiap kelompok di file ${res.disimpan ? "ditetapkan" : "akan ditetapkan"} sebagai tim polut. Bila bukan dia, ganti di dialog kelompok (tab “Kelompok & progres”).` }),
          h("ul", { class: "kk-polut-daftar" }, res.polut.map((x) => h("li", null, h("b", { text: `Kel ${x.kelompok}` }), h("span", { text: x.nama }))))) : null,
        (res.peringatan || []).length ? h("div", { class: "card" }, h("h2", { text: `Catatan (${res.peringatan.length})` }),
          h("ul", { class: "kk-list" }, res.peringatan.slice(0, 300).map((g) => h("li", { text: (g.baris ? `Baris ${g.baris}: ` : "") + g.pesan })))) : null);
    }

    function panelUpload(periode, komp, onSimpan) {
      if (periode.dikunci) return h("div", { class: "notice info", text: "Periode dikunci; daftar kelompok tidak dapat diubah." });
      const fFile = h("input", { type: "file", accept: ".csv,.txt,text/csv", "aria-label": "File CSV" });
      const fTeks = h("textarea", { class: "input", rows: 6, placeholder: "kelompok;nim;nama;email\n1;23/521212/TK/57490;Nama Mahasiswa;nama@mail.ugm.ac.id" });
      const fGanti = h("input", { type: "checkbox" });
      const hasil = h("div");
      let payload = null;
      const btnPeriksa = h("button", { class: "btn btn-outline", type: "button", text: "Periksa", on: { click: () => periksa(false) } });
      const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan ke database", disabled: true, on: { click: () => periksa(true) } });
      [fFile, fTeks, fGanti].forEach((f) => f.addEventListener("change", () => { payload = null; btnSimpan.disabled = true; }));
      fTeks.addEventListener("input", () => { payload = null; btnSimpan.disabled = true; if (fTeks.value && fFile.files.length) kosongkanFile(fFile); });
      fFile.addEventListener("change", () => { if (fFile.files.length) fTeks.value = ""; });
      async function siapkan() {
        const teks = fFile.files && fFile.files[0] ? await bacaFile(fFile) : fTeks.value;
        if (!teks.trim()) throw new Error("Pilih file CSV atau tempel isinya terlebih dahulu.");
        const { sep, rows } = uraiCsv(teks);
        if (rows.length < 2) throw new Error("File harus berisi baris judul dan minimal satu baris data.");
        const { peta, abaikan } = petaKolom(rows[0]);
        if (!("kelompok" in peta) || !("nim" in peta)) throw new Error("Kolom wajib “kelompok” dan “nim” tidak ditemukan di baris judul.");
        const data = rows.slice(1).map((r, i) => {
          const o = { baris: i + 2 };
          Object.entries(peta).forEach(([k, idx]) => { o[k] = String(r[idx] ?? "").trim(); });
          return o;
        });
        return { data, sep, abaikan, peta };
      }
      async function periksa(simpan) {
        try {
          btnPeriksa.disabled = btnSimpan.disabled = true;
          if (!simpan || !payload) payload = await siapkan();
          if (simpan) {
            const ok = await dialog({ title: "Simpan daftar kelompok?", ok: "Simpan",
              body: fGanti.checked ? "Mode GANTI: mahasiswa yang tidak ada di file akan dikeluarkan (atau ditandai mundur bila sudah punya nilai)." : "Kelompok dan anggota di file akan ditambahkan/diperbarui." });
            if (!ok) { btnPeriksa.disabled = false; btnSimpan.disabled = false; return; }
          }
          const res = await q(SP().rpc("kk_impor_kelompok", { p_periode_id: periode.id, p_baris: payload.data, p_simpan: simpan, p_ganti: fGanti.checked }));
          const kol = Object.keys(payload.peta);
          isiUlang(hasil, 
            h("p", { class: "muted small", text: `Terbaca ${payload.data.length} baris · pemisah “${payload.sep === "\t" ? "tab" : payload.sep}” · kolom: ${kol.join(", ")}` +
              (payload.abaikan.length ? ` · diabaikan: ${payload.abaikan.join(", ")}` : "") }),
            laporanImpor(res, [["baris", "Baris"], ["kelompok", "Kelompok"], ["kelompok_baru", "Kelompok baru"], ["mahasiswa_baru", "Mahasiswa baru"],
              ["anggota_baru", "Anggota baru"], ["pindah", "Pindah kelompok"], ["dikeluarkan", "Dikeluarkan"], ["mundur", "Ditandai mundur"]]));
          btnSimpan.disabled = !res.ok || res.disimpan;
          btnPeriksa.disabled = false;
          if (res.disimpan) { toast("Daftar kelompok tersimpan. Lanjutkan ke “Atur penilai” dan “Lokasi”.", "ok"); payload = null; kosongkanFile(fFile); onSimpan && setTimeout(onSimpan, 1200); }
        } catch (e) { toast(pesanError(e), "bad"); btnPeriksa.disabled = false; }
      }
      return h("div", null,
        h("div", { class: "card" }, h("h2", { text: "1. Siapkan file" }),
          h("p", null, "Satu baris per mahasiswa dengan kolom ", h("code", { text: "kelompok, nim, nama, email" }),
            ". Pemisah boleh koma (,) atau titik koma (;). Nama wajib bila NIM belum terdaftar; email opsional. ",
            "Orang pertama di setiap kelompok otomatis menjadi tim polut dan dapat diganti kemudian. ",
            "Dosen penilai diatur di tab “Atur penilai”, lokasi di tab “Lokasi (peta)”."),
          h("div", { class: "actions", style: { marginTop: "10px" } },
            h("a", { class: "btn btn-outline btn-sm", href: "assets/template/kk_kelompok.csv", download: "template_kelompok_kk.csv", text: "Unduh template CSV" }),
            h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Unduh daftar saat ini (CSV)", on: { click: () => eksporKelompok(periode, komp) } }))),
        h("div", { class: "card" }, h("h2", { text: "2. Unggah & periksa" }),
          h("div", { class: "form-grid" },
            h("div", { class: "field span-all" }, zonaFile(fFile, { judul: "Pilih file CSV atau seret ke sini", hint: ".csv · maks. 2 MB" })),
            h("div", { class: "field span-all" }, h("label", { text: "…atau tempel isi CSV / salin dari Excel" }), fTeks),
            h("label", { class: "kk-check span-all" }, fGanti, " Ganti seluruh daftar (mahasiswa yang tidak ada di file dikeluarkan)")),
          h("div", { class: "actions end", style: { marginTop: "12px" } }, btnPeriksa, btnSimpan)),
        hasil);
    }
    async function eksporKelompok(periode, komp) {
      try {
        const ang = await q(SP().from("v_kk_anggota").select("kelompok_no,nim,nama,email,status,urutan").eq("periode_id", periode.id).order("kelompok_no").order("urutan"));
        unduhCsv(`Kelompok KK ${periode.kode.replace("/", "-")}.csv`, ["kelompok", "nim", "nama", "email"],
          ang.filter((a) => a.status === "aktif").map((a) => [a.kelompok_no, a.nim, a.nama, a.email || ""]));
      } catch (e) { toast(pesanError(e), "bad"); }
    }

    function panelImporNilai(periode, komp, onSimpan) {
      if (periode.dikunci) return h("div", { class: "notice info", text: "Periode dikunci; nilai tidak dapat diimpor." });
      const fKomp = h("select", { class: "input" }, komp.map((k) => h("option", { value: k.kode, text: `${k.nama}${k.pengisi === "admin" ? " (diisi admin)" : ""}`, selected: k.pengisi === "admin" })));
      const fFile = h("input", { type: "file", accept: ".csv,.txt,text/csv", "aria-label": "File CSV nilai" });
      const fTeks = h("textarea", { class: "input", rows: 6, placeholder: "nim;skor\n23/521212/TK/57490;81,7" });
      const fFinal = h("input", { type: "checkbox", checked: true });
      const hasil = h("div");
      const ket = h("p", { class: "muted small" });
      function ubahKet() {
        const k = komp.find((x) => x.kode === fKomp.value);
        ket.textContent = k && k.jumlah_butir > 1
          ? `Komponen ini punya ${k.jumlah_butir} butir: kolom nim lalu kolom 1, 2, … ${k.jumlah_butir} (nomor butir). Gunakan untuk memasukkan nilai dari formulir kertas.`
          : "Kolom: nim dan skor (0–100, koma atau titik desimal). Contoh: ekspor nilai Tes Awal (tes daring).";
      }
      fKomp.addEventListener("change", ubahKet); ubahKet();
      let payload = null;
      const btnPeriksa = h("button", { class: "btn btn-outline", type: "button", text: "Periksa", on: { click: () => jalan(false) } });
      const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan nilai", disabled: true, on: { click: () => jalan(true) } });
      [fKomp, fFile, fTeks, fFinal].forEach((f) => f.addEventListener(f === fTeks ? "input" : "change", () => { payload = null; btnSimpan.disabled = true; }));
      fTeks.addEventListener("input", () => { if (fTeks.value && fFile.files.length) kosongkanFile(fFile); });
      fFile.addEventListener("change", () => { if (fFile.files.length) fTeks.value = ""; });
      async function siapkan() {
        const teks = fFile.files && fFile.files[0] ? await bacaFile(fFile) : fTeks.value;
        if (!teks.trim()) throw new Error("Pilih file CSV atau tempel isinya.");
        const { rows } = uraiCsv(teks);
        if (rows.length < 2) throw new Error("File harus berisi baris judul dan minimal satu baris data.");
        const judul = rows[0].map(kunciKolom);
        const iNim = judul.findIndex((j) => j === "nim");
        if (iNim < 0) throw new Error("Kolom “nim” tidak ditemukan di baris judul.");
        const kolSkor = judul.map((j, i) => [j, i]).filter(([j, i]) => i !== iNim && (j === "skor" || j === "nilai" || /^\d+$/.test(j)));
        if (!kolSkor.length) throw new Error("Kolom skor tidak ditemukan (pakai judul “skor”, atau nomor butir 1, 2, 3…).");
        return rows.slice(1).map((r, i) => {
          const o = { baris: i + 2, nim: String(r[iNim] || "").trim() };
          kolSkor.forEach(([j, idx]) => { o[j === "nilai" ? "skor" : j] = String(r[idx] ?? "").trim(); });
          return o;
        });
      }
      async function jalan(simpan) {
        try {
          btnPeriksa.disabled = btnSimpan.disabled = true;
          if (!simpan || !payload) payload = await siapkan();
          const res = await q(SP().rpc("kk_impor_nilai", { p_periode_id: periode.id, p_komponen: fKomp.value, p_baris: payload, p_final: fFinal.checked, p_simpan: simpan }));
          isiUlang(hasil, laporanImpor(res, [["mahasiswa", "Mahasiswa"], ["skor", "Skor"], ["kelompok_final", "Kelompok final"]]));
          btnSimpan.disabled = !res.ok || res.disimpan;
          btnPeriksa.disabled = false;
          if (res.disimpan) { toast("Nilai tersimpan.", "ok"); payload = null; kosongkanFile(fFile); }
        } catch (e) { toast(pesanError(e), "bad"); btnPeriksa.disabled = false; }
      }
      return h("div", null,
        h("div", { class: "card" }, h("h2", { text: "Impor nilai per NIM" }),
          h("div", { class: "form-grid" },
            h("div", { class: "field" }, h("label", { text: "Komponen" }), fKomp),
            h("div", { class: "field span-all" }, ket),
            h("div", { class: "field span-all" }, zonaFile(fFile, { judul: "Pilih file CSV nilai atau seret ke sini", hint: ".csv · kolom nim;skor" })),
            h("div", { class: "field span-all" }, h("label", { text: "…atau tempel isi CSV" }), fTeks),
            h("label", { class: "kk-check span-all" }, fFinal, " Kunci (final) kelompok yang nilainya sudah lengkap")),
          h("div", { class: "actions", style: { marginTop: "12px", justifyContent: "space-between" } },
            h("a", { class: "btn btn-ghost btn-sm", href: "assets/template/kk_nilai_elok.csv", download: "template_nilai_tes_awal.csv", text: "Unduh template" }),
            h("div", { class: "actions" }, btnPeriksa, btnSimpan))),
        hasil);
    }

    async function panelKomponen(periode, komp) {
      const butir = await q(SP().from("kk_butir").select("komponen_id,no,pi,clo,uraian,bobot").in("komponen_id", komp.map((k) => k.id)).order("no"));
      async function atur(k, buka, el) {
        try { await q(SP().rpc("kk_atur_komponen", { p_komponen_id: k.id, p_dibuka: buka })); k.dibuka = buka; toast(`${k.nama} ${buka ? "dibuka" : "ditutup"}.`, "ok"); }
        catch (e) { el.checked = !buka; toast(pesanError(e), "bad"); }
      }
      return h("div", null,
        h("p", { class: "muted", style: { marginBottom: "12px" }, text: "Komponen yang dibuka tampil sebagai kartu di dashboard dosen penilai. Bobot dan rubrik hanya dapat diubah superadmin." }),
        komp.map((k) => {
          const sw = h("input", { type: "checkbox", checked: k.dibuka, disabled: periode.dikunci || k.pengisi === "admin", on: { change: (e) => atur(k, e.target.checked, e.target) } });
          return h("div", { class: "card" },
            h("div", { class: "split" },
              h("div", null, h("h2", { style: { marginBottom: "2px" }, text: `${k.urutan}. ${k.nama}` }),
                h("span", { class: "muted small", text: `${Number(k.bobot)}% nilai akhir · ${k.jumlah_butir} butir · ${k.pengisi === "admin" ? "diisi admin" : (k.peran_penilai || "penilai")}` })),
              k.pengisi === "admin" ? h("span", { class: "badge dim", text: "Tanpa kartu dosen" })
                : h("label", { class: "kk-switch" }, sw, h("span", { text: "Kartu dosen dibuka" }))),
            h("details", { style: { marginTop: "10px" } }, h("summary", { text: "Lihat butir" }),
              h("table", { class: "data", style: { marginTop: "8px" } }, h("thead", null, h("tr", null, ["No", "PI", "Uraian", "Bobot"].map((t) => h("th", { text: t })))),
                h("tbody", null, butir.filter((b) => b.komponen_id === k.id).map((b) => h("tr", null, h("td", { text: b.no }), h("td", { text: b.pi || "—" }),
                  h("td", null, h("div", { text: b.uraian }), b.clo ? h("div", { class: "muted small", text: b.clo }) : null), h("td", { class: "num", text: Number(b.bobot) })))))));
        }));
    }

    /* --------------------------------------------------------- pilih file (seret & lepas) */
    /** Membungkus <input type=file> menjadi zona pilih file yang rapi. Input tetap dipakai apa adanya (input.files). */
    function zonaFile(input, { judul = "Pilih file atau seret ke sini", hint = "" } = {}) {
      input.classList.add("sr-only");
      const nama = h("span", { class: "kk-drop-nama" });
      const hapus = h("button", { type: "button", class: "btn btn-ghost btn-sm kk-drop-hapus", text: "Hapus", hidden: true,
        on: { click: (e) => { e.preventDefault(); e.stopPropagation(); kosongkanFile(input); } } });
      const zona = h("label", { class: "kk-drop" }, input,
        h("span", { class: "kk-drop-ikon", "aria-hidden": "true", text: "⬆" }),
        h("span", { class: "kk-drop-teks" }, h("b", { text: judul }), hint ? h("small", { text: hint }) : null, nama), hapus);
      const segar = () => {
        const f = input.files && input.files[0];
        zona.classList.toggle("ada", !!f);
        nama.textContent = f ? `${f.name} · ${f.size < 1024 * 1024 ? Math.max(1, Math.round(f.size / 1024)) + " KB" : (f.size / 1048576).toFixed(1) + " MB"}` : "";
        hapus.hidden = !f;
      };
      input.addEventListener("change", segar);
      ["dragenter", "dragover"].forEach((ev) => zona.addEventListener(ev, (e) => { e.preventDefault(); zona.classList.add("seret"); }));
      ["dragleave", "drop"].forEach((ev) => zona.addEventListener(ev, () => zona.classList.remove("seret")));
      zona.addEventListener("drop", (e) => {
        e.preventDefault();
        if (e.dataTransfer && e.dataTransfer.files.length) { input.files = e.dataTransfer.files; input.dispatchEvent(new Event("change")); }
      });
      return zona;
    }
    function kosongkanFile(input) { input.value = ""; input.dispatchEvent(new Event("change")); }

    /* ================================================================ ATUR PENILAI (interaktif) */
    async function panelPenilai(periode, komp, onUbah) {
      const [kel, ang, pen, dosen] = await Promise.all([
        q(SP().from("kk_kelompok").select("id,no,lokasi").eq("periode_id", periode.id).order("no")),
        q(SP().from("v_kk_anggota").select("*").eq("periode_id", periode.id)),
        q(SP().from("v_kk_penilaian").select("*").eq("periode_id", periode.id)),
        api.dosenList(),
      ]);
      const kompP = komp.filter((k) => k.pengisi === "penilai"), nPolut = ang.filter(adalahPolut).length, penTim = ringkasPolut(pen);
      const idSel = (kelId, k) => kelId + "|" + k.id, TIM = "tim";   // TIM = baris Tim Polut: satu dosen untuk semua kelompok
      if (!kel.length) return h("div", { class: "empty", text: "Belum ada kelompok. Unggah daftar kelompok lewat tab “Upload kelompok (CSV)”." });
      const aktifDosen = dosen.filter((d) => d.status !== "Nonaktif");
      const namaDosen = Object.fromEntries(dosen.map((d) => [d.orang_id, d]));
      const awal = {}, kunci = {}, sel = {}, cek = {};
      pen.filter((p) => !p.polut).forEach((p) => { const key = idSel(p.kelompok_id, { id: p.komponen_id }); awal[key] = p.penilai_id || ""; kunci[key] = p.dikunci; });
      kompP.forEach((kp) => { awal[idSel(TIM, kp)] = kp.penilai_polut_id || ""; });
      const nAng = {};
      ang.filter((a) => a.status === "aktif").forEach((a) => { nAng[a.kelompok_id] = (nAng[a.kelompok_id] || 0) + 1; });
      const beku = periode.dikunci;
      const opsi = (pilih, kosong = "—") => [h("option", { value: "", text: kosong }),
        ...aktifDosen.concat(pilih && !aktifDosen.find((d) => d.orang_id === pilih) && namaDosen[pilih] ? [namaDosen[pilih]] : [])
          .map((d) => h("option", { value: d.orang_id, text: `${d.kode_dosen || "—"} · ${d.nama}`, selected: d.orang_id === pilih }))];
      const infoUbah = h("span", { class: "muted small" });
      const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan perubahan", disabled: true, on: { click: simpan } });
      const btnBatal = h("button", { class: "btn btn-outline", type: "button", text: "Batalkan", disabled: true, on: { click: () => { dirty = false; onUbah && onUbah(); } } });
      const bebanBox = h("div");
      function perubahan() {
        return Object.entries(sel).filter(([key, el]) => el.value !== (awal[key] || "")).map(([key, el]) => {
          const [baris, komponen] = key.split("|");
          return { ...(baris === TIM ? { tim_polut: true } : { kelompok_id: baris }), komponen_id: Number(komponen), penilai_id: el.value || null };
        });
      }
      function segar() {
        const ub = perubahan();
        Object.entries(sel).forEach(([key, el]) => el.classList.toggle("kk-ubah", el.value !== (awal[key] || "")));
        infoUbah.textContent = ub.length ? `${ub.length} perubahan belum disimpan` : "Tidak ada perubahan";
        btnSimpan.disabled = btnBatal.disabled = !ub.length;
        dirty = ub.length > 0;
        // beban dosen (langsung dari pilihan di layar)
        const beban = {};   // dosen → { kel: { komponen: jumlah kelompok }, tim: { komponen: true }, total }
        Object.entries(sel).forEach(([key, el]) => {
          if (!el.value) return;
          const [asal, kol] = key.split("|"), b = (beban[el.value] ||= { kel: {}, tim: {}, total: 0 });
          b.total++;
          if (asal === TIM) b.tim[kol] = true; else b.kel[kol] = (b.kel[kol] || 0) + 1;
        });
        const baris = Object.entries(beban).map(([id, b]) => ({ d: namaDosen[id] || { nama: "?" }, ...b }))
          .sort((a, b) => b.total - a.total || String(a.d.nama).localeCompare(String(b.d.nama), "id"));
        const kosong = Object.entries(sel).filter(([key, el]) => !el.value && !opsional.has(key)).length;
        isiUlang(bebanBox, h("details", { class: "card kk-beban" },
          h("summary", null, h("b", { text: "Beban dosen" }), h("span", { class: "muted small", text: ` · ${baris.length} dosen · ${kosong} sel belum ada penilai` })),
          h("div", { class: "table-wrap", style: { marginTop: "10px" } }, h("table", { class: "data" },
            h("thead", null, h("tr", null, h("th", { text: "Dosen" }), kompP.map((k) => h("th", { class: "num", text: singkat(k) })), h("th", { class: "num", text: "Total" }))),
            h("tbody", null, baris.map((x) => h("tr", null, h("td", null, h("b", { text: x.d.kode_dosen || "" }), " ", x.d.nama),
              kompP.map((k) => h("td", { class: "num", text: [x.kel[k.id], x.tim[k.id] && "Polut"].filter(Boolean).join(" + ") })), h("td", { class: "num", text: x.total }))))))));
      }
      // isi massal
      const mKomp = h("select", { class: "input", "aria-label": "Komponen" }, kompP.map((k) => h("option", { value: k.id, text: k.nama })));
      const mDosen = h("select", { class: "input", "aria-label": "Dosen" }, opsi("", "— kosongkan —"));
      function terapkanMassal() {
        const dipilih = kel.filter((k) => cek[k.id].checked);
        if (!dipilih.length) return toast("Centang dulu kelompok yang akan diisi.");
        let lewat = 0;
        dipilih.forEach((k) => {
          const el = sel[idSel(k.id, { id: mKomp.value })];
          if (el.disabled) { lewat++; return; }
          if (mDosen.value && !Array.from(el.options).some((o) => o.value === mDosen.value)) el.append(...opsi(mDosen.value).slice(1).filter((o) => o.value === mDosen.value));
          el.value = mDosen.value;
        });
        segar();
        toast(`${dipilih.length - lewat} kelompok diisi${lewat ? `, ${lewat} dilewati (nilai sudah final)` : ""}. Klik “Simpan perubahan”.`);
      }
      const cekSemua = h("input", { type: "checkbox", "aria-label": "Pilih semua kelompok", on: { change: (e) => kel.forEach((k) => { cek[k.id].checked = e.target.checked; }) } });
      const opsional = new Set();   // sel yang boleh kosong
      const barisTim = !nPolut ? null : h("tr", { class: "kk-baris-polut" }, h("td"),
        h("td", { class: "nowrap" }, h("b", { text: "Tim Polut" }), h("div", { class: "muted small", text: `${nPolut} mhs` })),
        kompP.map((kp) => {
          if (!(kp.kode in PENILAI_POLUT)) return h("td", { class: "muted", text: "—" });
          const key = idSel(TIM, kp), x = penTim[kp.kode], final = !!x && x.terkirim > 0, wajib = PENILAI_POLUT[kp.kode];
          if (!wajib) opsional.add(key);
          sel[key] = h("select", { class: "input kk-pilih", disabled: beku || final, title: final ? "Ada nilai tim polut yang sudah final — buka kunci dulu untuk mengganti penilai" : "",
            "aria-label": `Penilai tim polut ${singkat(kp)}`, on: { change: segar } }, opsi(awal[key], wajib ? "—" : "— opsional —"));
          return h("td", null, sel[key], final ? h("span", { class: "badge ok kk-mini", text: x.status === "final" ? "final" : `${x.terkirim}/${x.orang} final` }) : null);
        }));
      const tbody = h("tbody", null, barisTim, kel.map((k) => {
        cek[k.id] = h("input", { type: "checkbox", "aria-label": `Pilih kelompok ${k.no}` });
        return h("tr", null,
          h("td", null, cek[k.id]),
          h("td", { class: "nowrap" }, h("b", { text: "Kel " + k.no }), h("div", { class: "muted small", text: `${nAng[k.id] || 0} mhs${k.lokasi ? " · Lokasi " + k.lokasi : ""}` })),
          kompP.map((kp) => {
            const key = idSel(k.id, kp);
            const el = h("select", { class: "input kk-pilih", disabled: beku || !!kunci[key], title: kunci[key] ? "Nilai sudah final — buka kunci dulu untuk mengganti penilai" : "",
              "aria-label": `${kp.nama} kelompok ${k.no}`, on: { change: segar } }, opsi(awal[key] || ""));
            sel[key] = el;
            return h("td", null, el, kunci[key] ? h("span", { class: "badge ok kk-mini", text: "final" }) : null);
          }));
      }));
      async function simpan() {
        const ub = perubahan();
        if (!ub.length) return;
        try {
          btnSimpan.disabled = true;
          await simpanPenugasan(periode, ub);
          dirty = false;
          onUbah && onUbah();
        } catch (e) { toast(pesanError(e), "bad"); btnSimpan.disabled = false; }
      }
      const wrap = h("div", null,
        beku ? h("div", { class: "notice info", text: "Periode dikunci; penugasan tidak dapat diubah." }) : null,
        h("p", { class: "muted", style: { marginBottom: "10px" },
          text: "Pilih dosen untuk setiap kelompok dan komponen, atau centang beberapa kelompok lalu pakai “Isi massal”. Perubahan baru tersimpan setelah klik “Simpan perubahan”."
            + (nPolut ? " Baris “Tim Polut” berlaku untuk seluruh tim polut: di Shift 1 mereka dinilai terpisah dari kelompoknya; di Studio opsional, dan nilainya dirata-rata dengan nilai dosen kelompok." : "") }),
        beku ? null : h("div", { class: "toolbar kk-massal" }, h("b", { text: "Isi massal:" }), mKomp, mDosen,
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Terapkan ke kelompok tercentang", on: { click: terapkanMassal } })),
        h("div", { class: "table-wrap" }, h("table", { class: "data kk-penilai kk-rapat" },
          h("thead", null, h("tr", null, h("th", null, cekSemua), h("th", { text: "Kelompok" }),
            kompP.map((k) => h("th", { title: k.nama }, singkat(k), h("small", { text: k.peran_penilai || "Penilai" }))))), tbody)),
        bebanBox,
        beku ? null : h("div", { class: "scorebar" }, infoUbah, h("div", { class: "actions" }, btnBatal, btnSimpan)));
      segar();
      return wrap;
    }

    /* ================================================================ LOKASI (peta) */
    const VENDOR = (p) => new URL("js/vendor/" + p, document.baseURI).href;
    let janjiLeaflet = null, janjiGeo = null;
    function muatLeaflet() {
      if (window.L) return Promise.resolve(window.L);
      return (janjiLeaflet ||= new Promise((resolve, reject) => {
        document.head.append(h("link", { rel: "stylesheet", href: VENDOR("leaflet-1.9.4/leaflet.css") }));
        const sc = h("script", { src: VENDOR("leaflet-1.9.4/leaflet.js") });
        sc.onload = () => resolve(window.L);
        sc.onerror = () => { janjiLeaflet = null; reject(new Error("Pustaka peta gagal dimuat. Periksa koneksi lalu coba lagi.")); };
        document.head.append(sc);
      }));
    }
    function muatGeo() { return (janjiGeo ||= import(VENDOR("geo-bundle-1.min.js")).catch((e) => { janjiGeo = null; throw e; })); }
    let janjiTulis = null;   // penulis GeoParquet: dimuat hanya saat admin mengunduh .parquet
    function muatTulis() { return (janjiTulis ||= import(VENDOR("geo-tulis-1.min.js")).catch((e) => { janjiTulis = null; throw e; })); }

    /**
     * Unduh satu set lokasi tersimpan sebagai GeoJSON atau GeoParquet (untuk disunting di QGIS lalu diunggah lagi).
     * Atribut: id, lokasi, luas (hektare), kelompok (nomor kelompok periode ini bila set sedang dipakai).
     * GeoJSON boleh dalam WGS 84 atau CRS proyeksi (mis. UTM 49S); GeoParquet selalu WGS 84 (OGC:CRS84).
     */
    async function unduhLokasi(set, format, crs, kelByLok) {
      const rows = (await q(SP().from("kk_lokasi").select("id,fid,kode,luas,geom").eq("set_id", set.id))).sort((x, y) => urutKode(x.kode, y.kode));
      if (!rows.length) throw new Error("Set ini tidak berisi poligon.");
      const proyeksi = format === "geojson" && crs && crs !== "4326";
      let ubah = (c) => [Math.round(c[0] * 1e7) / 1e7, Math.round(c[1] * 1e7) / 1e7];
      if (proyeksi) {
        const def = defProj(crs);
        if (!def) throw new Error(`CRS EPSG:${crs} belum didukung.`);
        const pj = (await muatGeo()).proj4("EPSG:4326", def);
        ubah = (c) => pj.forward([Number(c[0]), Number(c[1])]).map((v) => Math.round(v * 1000) / 1000);
      }
      const fitur = rows.map((l) => ({
        type: "Feature",
        properties: { id: l.fid, lokasi: l.kode, luas: l.luas === null || l.luas === undefined ? null : Math.round(Number(l.luas) / 100) / 100,
          kelompok: kelByLok && kelByLok[l.id] ? kelByLok[l.id].no : null },
        geometry: petaKoordinat(l.geom, ubah),
      }));
      const dasar = (set.nama || "lokasi-kk").replace(/[\\/:*?"<>|]+/g, "-").trim();
      const akhiran = proyeksi ? `EPSG${crs}` : "WGS84";
      let blob, nama;
      if (format === "parquet") {
        const T = await muatTulis();
        const tipe = [...new Set(fitur.map((f) => f.geometry.type))];
        const bbox = [Infinity, Infinity, -Infinity, -Infinity];
        const jelajah = (c) => { if (Array.isArray(c[0])) c.forEach(jelajah); else { bbox[0] = Math.min(bbox[0], c[0]); bbox[1] = Math.min(bbox[1], c[1]); bbox[2] = Math.max(bbox[2], c[0]); bbox[3] = Math.max(bbox[3], c[1]); } };
        fitur.forEach((f) => jelajah(f.geometry.coordinates));
        const geo = { version: "1.1.0", primary_column: "geometry",
          columns: { geometry: { encoding: "WKB", geometry_types: tipe, bbox } } };   // tanpa "crs" = OGC:CRS84 (WGS 84 lon/lat)
        const buf = T.parquetWriteBuffer({
          columnData: [
            { name: "id", data: fitur.map((f) => f.properties.id), type: "INT32" },
            { name: "lokasi", data: fitur.map((f) => f.properties.lokasi), type: "STRING" },
            { name: "luas", data: fitur.map((f) => f.properties.luas), type: "DOUBLE" },
            { name: "kelompok", data: fitur.map((f) => f.properties.kelompok), type: "INT32" },
            { name: "geometry", data: fitur.map((f) => T.geojsonToWkb(f.geometry)), type: "BYTE_ARRAY" },
          ],
          kvMetadata: [{ key: "geo", value: JSON.stringify(geo) }],
        });
        blob = new Blob([buf], { type: "application/vnd.apache.parquet" });
        nama = `${dasar}_${akhiran}.parquet`;
      } else {
        const gj = { type: "FeatureCollection", name: dasar };
        if (proyeksi) gj.crs = { type: "name", properties: { name: `urn:ogc:def:crs:EPSG::${crs}` } };
        gj.features = fitur;
        blob = new Blob([JSON.stringify(gj)], { type: "application/geo+json" });
        nama = `${dasar}_${akhiran}.geojson`;
      }
      const a = h("a", { href: URL.createObjectURL(blob), download: nama });
      document.body.append(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(a.href), 10000);
      return { nama, jumlah: fitur.length };
    }

    function petaDasar(L, el) {
      const osm = L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", { maxZoom: 19, attribution: "© OpenStreetMap" });
      const citra = L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
        { maxZoom: 19, attribution: "Citra © Esri, Maxar, Earthstar Geographics" });
      const peta = L.map(el, { layers: [citra], zoomControl: true, scrollWheelZoom: true }).setView([-7.8, 110.37], 11);
      L.control.layers({ "Citra satelit": citra, "OpenStreetMap": osm }, null, { position: "topright" }).addTo(peta);
      L.control.scale({ imperial: false }).addTo(peta);
      return peta;
    }
    /** Gaya poligon di peta admin dan Peta Lokasi dosen: hijau = ditempati kelompok, kuning putus-putus = belum. */
    const GAYA_LOKASI = {
      ada: { color: "#15803d", weight: 2, fillColor: "#22c55e", fillOpacity: .25 },
      belum: { color: "#f2b705", weight: 2, dashArray: "4 4", fillOpacity: .08 },
    };
    /** Luas disimpan dalam m²; ditampilkan dalam hektare (utama) dan m². */
    const fHa = (m2) => (Number(m2) / 10000).toLocaleString("id-ID", { minimumFractionDigits: 2, maximumFractionDigits: Number(m2) < 10000 ? 4 : 2 });
    const fM2 = (m2) => Number(m2).toLocaleString("id-ID", { maximumFractionDigits: Number(m2) < 100 ? 1 : 0 });
    const fLuas = (v) => v === null || v === undefined || v === "" ? "—" : `${fHa(v)} ha (${fM2(v)} m²)`;
    /** Urutan alami kode lokasi: A…Z, AA…; kode angka diurutkan sebagai angka. */
    const urutKode = (x, y) => x.length - y.length || x.localeCompare(y, "id", { numeric: true });

    async function petaLokasiDialog(lokasiId, judul) {
      const dlg = $("#dialog");
      const box = h("div", { class: "kk-peta kk-peta-kecil" });
      dlg.classList.add("wide");
      dlg.addEventListener("close", () => dlg.classList.remove("wide"), { once: true });
      isiUlang(dlg, h("div", { class: "dlg-body" }, h("h2", { text: `Peta lokasi · ${judul}` }), box),
        h("div", { class: "dlg-foot" }, h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => dlg.close() } })));
      dlg.showModal();
      try {
        const [L, rows] = await Promise.all([muatLeaflet(), q(SP().from("kk_lokasi").select("kode,luas,geom").eq("id", lokasiId))]);
        const l = rows[0];
        if (!l) throw new Error("Lokasi tidak ditemukan.");
        const peta = petaDasar(L, box);
        const lap = L.geoJSON(l.geom, { style: { color: "#f2b705", weight: 3, fillOpacity: .15 } }).addTo(peta);
        lap.bindTooltip(`Lokasi ${l.kode} · ${fLuas(l.luas)}`, { permanent: true, direction: "center", className: "kk-label" });
        peta.fitBounds(lap.getBounds(), { padding: [30, 30] });
        setTimeout(() => peta.invalidateSize(), 50);
        box.after(h("p", { class: "muted small", text: `Lokasi ${l.kode} · luas ${fLuas(l.luas)}` }));
      } catch (e) { isiUlang(box, h("div", { class: "notice bad", text: pesanError(e) })); }
    }

    /* ---- baca GeoJSON / GeoParquet → fitur WGS84 */
    const TM3 = { 23830: 94.5, 23831: 97.5, 23832: 100.5, 23833: 103.5, 23834: 106.5, 23835: 109.5, 23836: 112.5, 23837: 115.5,
      23838: 118.5, 23839: 121.5, 23840: 124.5, 23841: 127.5, 23842: 130.5, 23843: 133.5, 23844: 136.5, 23845: 139.5 };
    const TM3_NAMA = ["46.2", "47.1", "47.2", "48.1", "48.2", "49.1", "49.2", "50.1", "50.2", "51.1", "51.2", "52.1", "52.2", "53.1", "53.2", "54.1"];
    const OPSI_CRS = [["4326", "WGS 84 (lon/lat derajat)"],
      ...[46, 47, 48, 49, 50, 51, 52, 53, 54].map((z) => [String(32700 + z), `WGS 84 / UTM ${z}S`]),
      ...[46, 47, 48, 49, 50, 51, 52, 53].map((z) => [String(32600 + z), `WGS 84 / UTM ${z}N`]),
      ...Object.keys(TM3).map((c, i) => [c, `DGN95 / Indonesia TM-3 zona ${TM3_NAMA[i]}`]), ["3857", "Web Mercator (EPSG:3857)"]];
    function kodeEpsg(teks) {
      if (!teks) return null;
      const t = String(teks);
      if (/CRS84|EPSG:+4326\b|EPSG::4326/i.test(t)) return "4326";
      const m = t.match(/EPSG[^0-9]*(\d{4,5})/i);
      return m ? m[1] : null;
    }
    function defProj(kode) {
      const c = Number(kode);
      if (c === 4326) return null;
      if (c >= 32601 && c <= 32660) return `+proj=utm +zone=${c - 32600} +datum=WGS84 +units=m +no_defs`;
      if (c >= 32701 && c <= 32760) return `+proj=utm +zone=${c - 32700} +south +datum=WGS84 +units=m +no_defs`;
      if (TM3[c]) return `+proj=tmerc +lat_0=0 +lon_0=${TM3[c]} +k=0.9999 +x_0=200000 +y_0=1500000 +ellps=WGS84 +units=m +no_defs`;
      if (c === 3857) return "EPSG:3857";
      return undefined;   // tidak dikenal
    }
    function petaKoordinat(geom, fn) {
      const peta = (c) => Array.isArray(c[0]) ? c.map(peta) : fn(c);
      return { type: geom.type, coordinates: peta(geom.coordinates) };
    }
    /** Luas geodesik (m²) pendekatan bola, untuk fitur tanpa atribut luas. */
    function luasGeodesik(geom) {
      const R = 6378137, rad = Math.PI / 180;
      const cincin = (r) => { let a = 0; for (let i = 0; i < r.length - 1; i++) { const [x1, y1] = r[i], [x2, y2] = r[i + 1]; a += (x2 - x1) * rad * (2 + Math.sin(y1 * rad) + Math.sin(y2 * rad)); } return Math.abs(a * R * R / 2); };
      const poli = (p) => cincin(p[0]) - p.slice(1).reduce((a, r) => a + cincin(r), 0);
      return geom.type === "Polygon" ? poli(geom.coordinates) : geom.coordinates.reduce((a, p) => a + poli(p), 0);
    }
    const ambil = (props, nama) => { const k = Object.keys(props || {}).find((x) => nama.includes(x.toLowerCase())); return k === undefined ? undefined : props[k]; };
    const KOLOM_LUAS = ["luas", "luas_ha", "luasha", "luas_hektar", "luas_hektare", "ha", "hektar", "hektare", "area_ha",
      "luas_m2", "luasm2", "luas_m²", "area_m2", "m2", "area", "shape_area"];
    /** Satuan dari nama kolom: "ha" | "m2" | null (tidak jelas, mis. "luas"/"area"). */
    const satuanKolom = (k) => /(^|_)(ha|hektar|hektare)$|luasha/i.test(k) ? "ha" : /m2|m²|shape_area/i.test(k) ? "m2" : null;
    const kosong = (v) => v === undefined || v === null || String(v).trim() === "";
    const angka = (v) => typeof v === "number" ? v : Number(String(v).trim().replace(/\s/g, "").replace(/\.(?=\d{3}(\D|$))/g, "").replace(",", "."));
    async function bacaLokasi(file, crsPilihan, satuanPilihan, nomoriUlang) {
      const n = file.name.toLowerCase();
      if (file.size > 30 * 1024 * 1024) throw new Error("File terlalu besar (maks. 30 MB).");
      let mentah = [], crsFile = null;
      if (/\.(geo)?parquet$/.test(n)) {
        const G = await muatGeo();
        const buf = await file.arrayBuffer();
        const meta = await G.parquetMetadata(buf);
        const geoKv = (meta.key_value_metadata || []).find((kv) => kv.key === "geo");
        if (!geoKv) throw new Error("File Parquet bukan GeoParquet (metadata “geo” tidak ada).");
        const geo = JSON.parse(geoKv.value);
        const kol = geo.primary_column || Object.keys(geo.columns || {})[0];
        const c = (geo.columns || {})[kol] || {};
        const id = c.crs && (c.crs.id || (c.crs.ids || [])[0]);
        crsFile = c.crs === undefined ? "4326" : id ? (String(id.authority).toUpperCase() === "OGC" && /CRS84/i.test(String(id.code)) ? "4326" : String(id.code)) : null;
        const rows = await G.parquetReadObjects({ file: buf, compressors: G.compressors });
        mentah = rows.map((r) => { const { [kol]: g, ...props } = r; return { props, geom: g }; });
      } else {
        let gj;
        try { gj = JSON.parse(await file.text()); } catch (_) { throw new Error("File bukan GeoJSON yang valid."); }
        crsFile = gj.crs ? kodeEpsg(gj.crs.properties && gj.crs.properties.name) : "4326";
        const fs = gj.type === "FeatureCollection" ? gj.features : gj.type === "Feature" ? [gj] : [];
        mentah = (fs || []).map((f) => ({ props: f.properties || {}, geom: f.geometry }));
      }
      if (!mentah.length) throw new Error("File tidak berisi fitur.");
      const contoh = mentah.find((f) => f.geom && f.geom.coordinates);
      let x0 = contoh && contoh.geom.coordinates; while (Array.isArray(x0) && Array.isArray(x0[0])) x0 = x0[0];
      const tampakProyeksi = Array.isArray(x0) && (Math.abs(x0[0]) > 180 || Math.abs(x0[1]) > 90);
      let crs = crsPilihan || crsFile || (tampakProyeksi ? null : "4326");
      if (crs === "4326" && tampakProyeksi) crs = crsPilihan || null;
      const butuhCrs = !crs || defProj(crs) === undefined;
      const hasil = { fitur: [], peringatan: [], crs, crsFile, butuhCrs, tampakProyeksi };
      if (butuhCrs) return hasil;
      const def = defProj(crs);
      let ubah = (c) => [c[0], c[1]];
      if (def) { const G = await muatGeo(); const pj = G.proj4(def, "EPSG:4326"); ubah = (c) => pj.forward([Number(c[0]), Number(c[1])]); }
      const bulat = (v) => Math.round(v * 1e7) / 1e7;
      let kolomLuas = null, adaId = false;
      mentah.forEach((f, i) => {
        if (!f.geom || !["Polygon", "MultiPolygon"].includes(f.geom.type)) { hasil.peringatan.push(`Fitur ke-${i + 1}: bukan poligon — dilewati.`); return; }
        const p = f.props;
        const idv = ambil(p, ["id", "fid", "objectid", "no"]);
        const kode = ambil(p, ["lokasi", "kode", "blok", "nama", "name"]);
        const kLuas = Object.keys(p || {}).find((x) => KOLOM_LUAS.includes(x.toLowerCase()));
        const luasFile = kLuas === undefined || kosong(p[kLuas]) ? null : angka(p[kLuas]);
        if (kLuas !== undefined && !kolomLuas) kolomLuas = kLuas;
        if (kosong(kode)) { hasil.peringatan.push(`Fitur ke-${i + 1}: atribut “lokasi” kosong — dilewati.`); return; }
        const geom = petaKoordinat(f.geom, (c) => ubah(c).map(bulat));
        const fid = kosong(idv) ? NaN : Number(idv);
        if (Number.isInteger(fid) && fid >= 0) adaId = true;
        hasil.fitur.push({ fid: Number.isInteger(fid) && fid >= 0 ? fid : null, kode: String(kode).trim().toUpperCase(),
          luasFile: Number.isFinite(luasFile) ? luasFile : null, luasGeom: luasGeodesik(geom), geom });
      });

      // ---- satuan luas di file: pilihan admin → nama kolom → perbandingan dengan luas geometri
      const rasio = hasil.fitur.filter((f) => f.luasFile > 0 && f.luasGeom > 0).map((f) => f.luasFile / f.luasGeom).sort((a, b) => a - b);
      const median = rasio.length ? rasio[Math.floor(rasio.length / 2)] : null;
      const dariRasio = median === null ? null : median > 0.5 && median < 2 ? "m2" : median > 0.5e-4 && median < 2e-4 ? "ha" : null;
      let satuan = satuanPilihan || satuanKolom(kolomLuas || "") || dariRasio || "m2";
      hasil.satuan = satuan;
      hasil.kolomLuas = kolomLuas;
      hasil.satuanAsal = satuanPilihan ? "pilihan" : satuanKolom(kolomLuas || "") ? "kolom" : dariRasio ? "otomatis" : "anggapan";
      hasil.fitur.forEach((f) => {
        f.dihitung = f.luasFile === null;
        f.luas = f.dihitung ? Math.round(f.luasGeom * 10) / 10 : Math.round(f.luasFile * (satuan === "ha" ? 10000 : 1) * 100) / 100;
      });
      if (kolomLuas && rasio.length) {
        const ket = { pilihan: "dipilih", kolom: `dari nama kolom “${kolomLuas}”`, otomatis: "terdeteksi otomatis dari perbandingan dengan luas geometri", anggapan: "dianggap" }[hasil.satuanAsal];
        hasil.info = `Atribut luas (“${kolomLuas}”) dibaca dalam ${satuan === "ha" ? "hektare" : "m²"} (${ket}); disimpan dalam m², ditampilkan dalam ha dan m².`;
        const beda = hasil.fitur.filter((f) => !f.dihitung && f.luasGeom > 0 && Math.abs(f.luas / f.luasGeom - 1) > 0.2);
        if (beda.length) {
          const lain = satuan === "ha" ? "m²" : "hektare";
          hasil.peringatan.push(`${beda.length} poligon (${beda.slice(0, 5).map((f) => f.kode).join(", ")}${beda.length > 5 ? ", …" : ""}) luas atributnya berbeda > 20% dari luas geometri. ` +
            (dariRasio && dariRasio !== satuan ? `Nilai di file tampaknya dalam ${dariRasio === "ha" ? "hektare" : "m²"} — ubah pilihan “Satuan luas di file”.`
              : `Periksa satuan (mungkin ${lain}) atau nilai luas di file.`));
        }
      }
      if (hasil.fitur.some((f) => f.dihitung)) hasil.peringatan.push(`${hasil.fitur.filter((f) => f.dihitung).length} poligon tanpa atribut luas; luasnya dihitung dari geometri (bertanda *).`);

      // ---- urutan: lokasi A, B, C, …; id dari file, atau dinomori ulang mengikuti urutan lokasi
      hasil.fitur.sort((a, b) => urutKode(a.kode, b.kode));
      hasil.dinomoriUlang = !!nomoriUlang || !adaId || hasil.fitur.some((f) => f.fid === null);
      if (hasil.dinomoriUlang) {
        hasil.fitur.forEach((f, i) => { f.fid = i; });
        if (!nomoriUlang) hasil.peringatan.push("Atribut id tidak ada/tidak lengkap di file; id dinomori mengikuti urutan lokasi (A = 0, B = 1, …).");
      }
      const ganda = hasil.fitur.map((f) => f.kode).filter((k, i, a) => a.indexOf(k) !== i);
      if (ganda.length) hasil.peringatan.push(`Kode lokasi ganda: ${[...new Set(ganda)].join(", ")} — perbaiki file.`);
      const idGanda = hasil.fitur.map((f) => f.fid).filter((k, i, a) => a.indexOf(k) !== i);
      if (idGanda.length) hasil.peringatan.push(`Atribut id ganda: ${[...new Set(idGanda)].join(", ")} — perbaiki file atau centang “Nomori ulang id”.`);
      return hasil;
    }

    async function panelLokasi(periode, onUbah) {
      const [L, sets, kel] = await Promise.all([
        muatLeaflet(),
        q(SP().from("kk_lokasi_set").select("id,nama,sumber_file,crs_asal,created_at").order("created_at", { ascending: false })),
        q(SP().from("kk_kelompok").select("id,no,lokasi,lokasi_id").eq("periode_id", periode.id).order("no")),
      ]);
      const setAktif = sets.find((x) => x.id === periode.lokasi_set_id) || null;
      const lokasi = (setAktif ? await q(SP().from("kk_lokasi").select("id,fid,kode,luas,geom,bbox").eq("set_id", setAktif.id)) : [])
        .sort((x, y) => urutKode(x.kode, y.kode));   // A…Z, AA…
      const beku = periode.dikunci;
      const kelByLok = {};
      kel.forEach((k) => { if (k.lokasi_id) kelByLok[k.lokasi_id] = k; });

      // ---- pilih / unggah set
      const fSet = h("select", { class: "input", disabled: beku, "aria-label": "Set lokasi" },
        h("option", { value: "", text: "— tanpa set lokasi —" }),
        sets.map((x) => h("option", { value: x.id, selected: setAktif && x.id === setAktif.id, text: `${x.nama} (${tgl(x.created_at.slice(0, 10))})` })));
      async function pakaiSet() {
        if ((fSet.value || null) === (periode.lokasi_set_id || null)) return toast("Set ini sudah dipakai.");
        const ok = await dialog({ title: "Pakai set lokasi ini?", ok: "Pakai",
          body: "Penetapan lokasi dari set lain akan dilepas. Kelompok yang kode lokasinya sama dengan poligon di set baru langsung dihubungkan." });
        if (!ok) return;
        try {
          const r = await q(SP().rpc("kk_pakai_lokasi_set", { p_periode_id: periode.id, p_set_id: fSet.value || null }));
          toast(`Set lokasi dipakai; ${r.dicocokkan} kelompok otomatis terhubung.`, "ok"); onUbah && onUbah();
        } catch (e) { toast(pesanError(e), "bad"); }
      }
      async function hapusSet() {
        const x = sets.find((y) => y.id === fSet.value);
        if (!x) return;
        const ok = await dialog({ title: "Hapus set lokasi?", body: `“${x.nama}” beserta poligonnya dihapus dari server (hanya bila tidak dipakai periode mana pun).`, ok: "Hapus", danger: true });
        if (!ok) return;
        try { await q(SP().rpc("kk_hapus_lokasi_set", { p_set_id: x.id })); toast("Set lokasi dihapus.", "ok"); onUbah && onUbah(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      const kartuSet = h("div", { class: "card" }, h("h2", { text: "Set poligon lokasi" }),
        h("p", { class: "muted small", style: { marginBottom: "10px" },
          text: "Set lokasi disimpan di server dan dapat dipakai lagi pada periode berikutnya. Setiap poligon memiliki atribut id, lokasi (A, B, …), dan luas (disimpan dalam m², ditampilkan dalam ha)." }),
        h("div", { class: "toolbar", style: { marginBottom: 0 } }, fSet,
          beku ? null : h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Pakai untuk periode ini", on: { click: pakaiSet } }),
          beku || !sets.length ? null : h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Hapus set terpilih", on: { click: hapusSet } }),
          setAktif ? h("span", { class: "muted small", text: `${lokasi.length} poligon · ${setAktif.sumber_file || "—"}${setAktif.crs_asal ? " · CRS asal " + setAktif.crs_asal : ""}` }) : null));

      // ---- unggah set baru
      const fFile = h("input", { type: "file", accept: ".geojson,.json,.parquet,.geoparquet", "aria-label": "File GeoJSON atau GeoParquet" });
      const fNama = h("input", { class: "input", placeholder: "mis. Lokasi KK Bukit Bibis 2026" });
      const fCrs = h("select", { class: "input", "aria-label": "Sistem koordinat" }, h("option", { value: "", text: "Otomatis dari file" }),
        OPSI_CRS.map(([v, t]) => h("option", { value: v, text: `${t} · EPSG:${v}` })));
      const fSatuan = h("select", { class: "input", "aria-label": "Satuan luas di file" },
        [["", "Otomatis (nama kolom / dibandingkan geometri)"], ["ha", "Hektare (ha)"], ["m2", "Meter persegi (m²)"]].map(([v, t]) => h("option", { value: v, text: t })));
      const fUrut = h("input", { type: "checkbox", "aria-label": "Nomori ulang id mengikuti urutan lokasi" });
      const pratinjau = h("div");
      const btnSimpanSet = h("button", { class: "btn btn-primary", type: "button", text: "Simpan ke server & pakai untuk periode ini", disabled: true });
      let hasilBaca = null;
      async function baca() {
        hasilBaca = null; btnSimpanSet.disabled = true;
        const f = fFile.files && fFile.files[0];
        if (!f) return isiUlang(pratinjau);
        if (!fNama.value.trim() || fNama.value === fNama.dataset.auto) fNama.value = fNama.dataset.auto = f.name.replace(/\.[^.]+$/, "");
        isiUlang(pratinjau, h("div", { class: "loading-screen", style: { padding: "20px 0" } }, h("span", { class: "spinner" }), h("p", { text: "Membaca file…" })));
        try {
          const r = await bacaLokasi(f, fCrs.value || null, fSatuan.value || null, fUrut.checked);
          if (r.butuhCrs) {
            isiUlang(pratinjau, h("div", { class: "notice warn", text: `Koordinat di file tampak dalam meter (sistem proyeksi)${r.crsFile ? ` dengan CRS EPSG:${r.crsFile} yang belum didukung` : " tanpa keterangan CRS"}. Pilih sistem koordinat yang sesuai pada kolom “Sistem koordinat”, mis. WGS 84 / UTM 49S untuk Yogyakarta.` }));
            fCrs.focus(); return;
          }
          hasilBaca = r;
          const ganda = r.peringatan.some((p) => /ganda/.test(p));
          if (!fSatuan.value && r.kolomLuas) fSatuan.firstChild.textContent = `Otomatis → ${r.satuan === "ha" ? "hektare" : "m²"}`;
          btnSimpanSet.disabled = beku || !r.fitur.length || ganda;
          const prev = h("div", { class: "kk-peta kk-peta-kecil" });
          isiUlang(pratinjau,
            h("div", { class: "notice " + (r.fitur.length && !ganda ? "info" : "bad"),
              text: `${r.fitur.length} poligon terbaca · CRS ${r.crs === "4326" ? "WGS 84" : "EPSG:" + r.crs}${r.crs !== "4326" ? " → dikonversi ke WGS 84" : ""}.` }),
            r.info ? h("p", { class: "muted small", style: { margin: "0 0 8px" }, text: r.info }) : null,
            r.peringatan.length ? h("ul", { class: "kk-list", style: { marginBottom: "10px" } }, r.peringatan.map((p) => h("li", { text: p }))) : null,
            prev,
            h("div", { class: "table-wrap", style: { marginTop: "10px", maxHeight: "260px", overflowY: "auto" } }, h("table", { class: "data kk-lokasi-tabel" },
              h("thead", null, h("tr", null, ["id", "lokasi", "luas (ha)", "luas (m²)"].map((t) => h("th", { text: t })))),
              h("tbody", null, r.fitur.map((x) => h("tr", null, h("td", { class: "num", text: x.fid }), h("td", { text: x.kode }),
                h("td", { class: "num", text: fHa(x.luas) + (x.dihitung ? "*" : "") }), h("td", { class: "num", text: fM2(x.luas) + (x.dihitung ? "*" : "") })))))),
            h("p", { class: "muted small", style: { marginTop: "6px" }, text: "Diurutkan menurut lokasi (A, B, C, …). * = luas dihitung dari geometri." }));
          const pp = petaDasar(L, prev);
          const lap = L.geoJSON({ type: "FeatureCollection", features: r.fitur.map((x) => ({ type: "Feature", properties: { kode: x.kode }, geometry: x.geom })) },
            { style: { color: "#2f74e6", weight: 2, fillOpacity: .15 }, onEachFeature: (ft, ly) => ly.bindTooltip(ft.properties.kode, { permanent: true, direction: "center", className: "kk-label" }) }).addTo(pp);
          if (r.fitur.length) pp.fitBounds(lap.getBounds(), { padding: [20, 20] });
          setTimeout(() => pp.invalidateSize(), 50);
        } catch (e) { isiUlang(pratinjau, h("div", { class: "notice bad", text: pesanError(e) })); }
      }
      fFile.addEventListener("change", baca);
      fCrs.addEventListener("change", baca);
      fSatuan.addEventListener("change", () => { fSatuan.firstChild.textContent = "Otomatis (nama kolom / dibandingkan geometri)"; baca(); });
      fUrut.addEventListener("change", baca);
      btnSimpanSet.addEventListener("click", async () => {
        if (!hasilBaca) return;
        if (!fNama.value.trim()) { toast("Isi nama set lokasi.", "bad"); fNama.focus(); return; }
        try {
          btnSimpanSet.disabled = true;
          const f = fFile.files[0];
          const r = await q(SP().rpc("kk_simpan_lokasi_set", { p_nama: fNama.value.trim(), p_sumber: f ? f.name : null,
            p_crs: hasilBaca.crs === "4326" ? "EPSG:4326" : "EPSG:" + hasilBaca.crs, p_periode_id: periode.id,
            p_fitur: hasilBaca.fitur.map(({ fid, kode, luas, geom }) => ({ fid, kode, luas, geom })) }));
          toast(`${r.jumlah} poligon tersimpan; ${r.dicocokkan} kelompok otomatis terhubung.`, "ok");
          onUbah && onUbah();
        } catch (e) { toast(pesanError(e), "bad"); btnSimpanSet.disabled = false; }
      });
      // ---- unduh set tersimpan (GeoJSON / GeoParquet) → sunting di QGIS → unggah lagi sebagai set baru
      const crsAsal = (x) => (x && kodeEpsg(x.crs_asal)) || "4326";
      const uSet = h("select", { class: "input", "aria-label": "Set lokasi yang diunduh" },
        sets.map((x) => h("option", { value: x.id, selected: setAktif ? x.id === setAktif.id : false, text: `${x.nama}${setAktif && x.id === setAktif.id ? " (dipakai periode ini)" : ""}` })));
      const uFormat = h("select", { class: "input", "aria-label": "Format unduhan" },
        [["geojson", "GeoJSON (.geojson)"], ["parquet", "GeoParquet (.parquet)"]].map(([v, t]) => h("option", { value: v, text: t })));
      const uCrs = h("select", { class: "input", "aria-label": "Sistem koordinat unduhan" },
        OPSI_CRS.filter(([v]) => v !== "3857").map(([v, t]) => h("option", { value: v, text: `${t} · EPSG:${v}` })));
      const uHint = h("span", { class: "hint" });
      function aturUnduh() {
        const x = sets.find((y) => y.id === uSet.value);
        if (uFormat.value === "parquet") { uCrs.value = "4326"; uCrs.disabled = true; uHint.textContent = "GeoParquet selalu dalam WGS 84 (lon/lat)."; }
        else {
          uCrs.disabled = false;
          if (!uCrs.dataset.diubah) uCrs.value = crsAsal(x);
          uHint.textContent = crsAsal(x) !== "4326" ? `CRS asal set ini: EPSG:${crsAsal(x)}.` : "Set ini diunggah dalam WGS 84.";
        }
      }
      uSet.addEventListener("change", () => { delete uCrs.dataset.diubah; aturUnduh(); });
      uFormat.addEventListener("change", aturUnduh);
      uCrs.addEventListener("change", () => { uCrs.dataset.diubah = "1"; });
      const btnUnduh = h("button", { class: "btn btn-outline", type: "button", text: "Unduh", on: { click: async (e) => {
        const x = sets.find((y) => y.id === uSet.value);
        if (!x) return toast("Pilih set lokasi.", "bad");
        const b = e.currentTarget; b.disabled = true;
        try {
          const r = await unduhLokasi(x, uFormat.value, uCrs.value, setAktif && x.id === setAktif.id ? kelByLok : null);
          toast(`${r.jumlah} poligon diunduh: ${r.nama}`, "ok");
        } catch (err) { toast(pesanError(err), "bad"); }
        b.disabled = false;
      } } });
      const kartuUnduh = sets.length ? h("details", { class: "card kk-unduh" },
        h("summary", null, h("b", { text: "Unduh set lokasi (GeoJSON / GeoParquet)" })),
        h("p", { class: "muted small", style: { margin: "10px 0 0" },
          text: "Untuk perbaikan poligon: unduh, sunting di QGIS, lalu unggah lagi sebagai set baru. Kelompok otomatis terhubung lagi berdasarkan kode lokasi. Atribut: id, lokasi, luas (hektare), kelompok." }),
        h("div", { class: "form-grid", style: { marginTop: "12px" } },
          h("div", { class: "field" }, h("label", { text: "Set lokasi" }), uSet),
          h("div", { class: "field" }, h("label", { text: "Format" }), uFormat),
          h("div", { class: "field" }, h("label", { text: "Sistem koordinat" }), uCrs, uHint)),
        h("div", { class: "actions end", style: { marginTop: "12px" } }, btnUnduh)) : null;
      aturUnduh();

      const kartuUnggah = beku ? null : h("details", { class: "card kk-unggah", open: !setAktif },
        h("summary", null, h("b", { text: "Unggah set lokasi baru (GeoJSON / GeoParquet)" })),
        h("div", { class: "form-grid", style: { marginTop: "12px" } },
          h("div", { class: "field span-all" }, zonaFile(fFile, { judul: "Pilih file GeoJSON / GeoParquet atau seret ke sini", hint: ".geojson, .json, .parquet · atribut id, lokasi (A, B, …), luas (ha atau m²) · maks. 30 MB" })),
          h("div", { class: "field" }, h("label", { text: "Nama set" }), fNama),
          h("div", { class: "field" }, h("label", { text: "Sistem koordinat" }), fCrs, h("span", { class: "hint", text: "Biarkan otomatis bila file menyimpan CRS-nya." })),
          h("div", { class: "field" }, h("label", { text: "Satuan luas di file" }), fSatuan,
            h("span", { class: "hint", text: "Kolom luas boleh dalam ha atau m²; disimpan dalam m², ditampilkan dalam ha dan m²." })),
          h("div", { class: "field" }, h("label", { text: "Atribut id" }),
            h("label", { class: "kk-cek", style: { display: "inline-flex", alignItems: "center", gap: "8px", fontSize: "14px", minHeight: "40px", cursor: "pointer" } }, fUrut, h("span", { text: "Nomori ulang id mengikuti urutan lokasi (A = 0, B = 1, …)" }))),
          h("div", { class: "field span-all" }, pratinjau)),
        h("div", { class: "actions end", style: { marginTop: "12px" } }, btnSimpanSet));

      if (!setAktif) {
        return h("div", null, kartuSet, kartuUnggah,
          h("div", { class: "empty", style: { marginTop: "16px" }, text: "Periode ini belum memakai set lokasi. Pilih set yang sudah ada atau unggah file poligon." }));
      }

      // ---- set yang telanjur diunggah dengan luas hektare (tersimpan apa adanya sebagai m²)
      const rasioSet = lokasi.filter((l) => Number(l.luas) > 0).map((l) => Number(l.luas) / luasGeodesik(l.geom)).sort((a, b) => a - b);
      const medSet = rasioSet.length ? rasioSet[Math.floor(rasioSet.length / 2)] : null;
      const kartuKoreksi = !beku && medSet !== null && medSet > 0.5e-4 && medSet < 2e-4 ? h("div", { class: "notice warn kk-koreksi-luas" },
        h("span", { text: `Luas poligon set “${setAktif.nama}” tampaknya diunggah dalam hektare tetapi tersimpan sebagai m² (mis. lokasi ${lokasi[0].kode}: ${Number(lokasi[0].luas).toLocaleString("id-ID")} “m²”, ` +
          `luas geometri ≈ ${fHa(luasGeodesik(lokasi[0].geom))} ha). ` }),
        h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Koreksi: ubah ha → m²", on: { click: async (e) => {
          const ok = await dialog({ title: "Koreksi satuan luas?", ok: "Koreksi", body: `Semua luas pada set “${setAktif.nama}” dikalikan 10.000 (ha → m²). Tindakan tercatat.` });
          if (!ok) return;
          e.currentTarget.disabled = true;
          try { const r = await q(SP().rpc("kk_koreksi_luas_set", { p_set_id: setAktif.id, p_satuan_file: "ha" })); toast(`Luas ${r.jumlah} poligon dikoreksi.`, "ok"); onUbah && onUbah(); }
          catch (err) { toast(pesanError(err), "bad"); e.currentTarget.disabled = false; }
        } } })) : null;

      // ---- peta penetapan
      const petaEl = h("div", { class: "kk-peta" });
      const daftar = h("div", { class: "kk-lokasi-daftar" });
      const lapis = {};
      const warna = (l) => kelByLok[l.id] ? GAYA_LOKASI.ada : GAYA_LOKASI.belum;
      const labelLok = (l) => kelByLok[l.id] ? `${l.kode} · Kel ${kelByLok[l.id].no}` : l.kode;
      async function tetapkan(kelId, lokId) {
        const lain = lokId ? kelByLok[lokId] : null;
        if (lain && lain.id !== kelId) {
          const ok = await dialog({ title: "Pindahkan lokasi?", body: `Lokasi ini sedang dipakai Kelompok ${lain.no}. Pindahkan ke kelompok yang dipilih?`, ok: "Pindahkan" });
          if (!ok) return false;
        }
        try {
          await q(SP().rpc("kk_atur_lokasi", { p_kelompok_id: kelId, p_lokasi_id: lokId || null, p_pindah: true }));
          const k = kel.find((x) => x.id === kelId);
          if (k.lokasi_id) delete kelByLok[k.lokasi_id];
          if (lain && lain.id !== kelId) { lain.lokasi_id = null; lain.lokasi = null; }
          k.lokasi_id = lokId || null; k.lokasi = lokId ? lokasi.find((l) => l.id === lokId).kode : null;
          if (lokId) kelByLok[lokId] = k;
          gambarUlang(); isiDaftar();
          toast(lokId ? `Kelompok ${k.no} → lokasi ${k.lokasi}.` : `Lokasi Kelompok ${k.no} dilepas.`, "ok");
          return true;
        } catch (e) { toast(pesanError(e), "bad"); return false; }
      }
      function popup(l) {
        const s2 = h("select", { class: "input", disabled: beku }, h("option", { value: "", text: "— tidak dipakai —" }),
          kel.map((k) => h("option", { value: k.id, selected: kelByLok[l.id] && kelByLok[l.id].id === k.id,
            text: `Kelompok ${k.no}${k.lokasi_id && k.lokasi_id !== l.id ? ` (kini ${k.lokasi})` : ""}` })));
        const b = h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Simpan", disabled: beku, on: { click: async () => {
          const kini = kelByLok[l.id];
          if (!s2.value) { if (kini && await tetapkan(kini.id, null)) peta.closePopup(); return; }
          if (await tetapkan(s2.value, l.id)) peta.closePopup();
        } } });
        return h("div", { class: "kk-popup" }, h("b", { text: `Lokasi ${l.kode}` }), h("div", { class: "muted small", text: `id ${l.fid} · ${fLuas(l.luas)}` }),
          h("label", { class: "label", text: "Kelompok" }), s2, h("div", { class: "actions", style: { marginTop: "8px" } }, b));
      }
      const peta = petaDasar(L, petaEl);
      function gambarUlang() {
        lokasi.forEach((l) => {
          if (lapis[l.id]) lapis[l.id].remove();
          const ly = L.geoJSON(l.geom, { style: warna(l) });
          ly.bindTooltip(labelLok(l), { permanent: true, direction: "center", className: "kk-label" + (kelByLok[l.id] ? " ok" : "") });
          ly.bindPopup(() => popup(l), { minWidth: 220 });
          ly.addTo(peta);
          lapis[l.id] = ly;
        });
      }
      function isiDaftar() {
        const opsiLok = (k) => [h("option", { value: "", text: "—" }),
          ...lokasi.map((l) => h("option", { value: l.id, selected: k.lokasi_id === l.id,
            text: `${l.kode}${kelByLok[l.id] && kelByLok[l.id].id !== k.id ? ` (Kel ${kelByLok[l.id].no})` : ""}` }))];
        const tanpa = kel.filter((k) => !k.lokasi_id).length;
        isiUlang(daftar, h("div", { class: "split", style: { marginBottom: "8px" } }, h("b", { text: "Kelompok" }),
          h("span", { class: "badge " + (tanpa ? "warn" : "ok"), text: tanpa ? `${tanpa} belum berlokasi` : "Semua berlokasi" })),
          kel.map((k) => {
            const s2 = h("select", { class: "input", disabled: beku, "aria-label": `Lokasi kelompok ${k.no}`,
              on: { change: async (e) => { if (!(await tetapkan(k.id, e.target.value ? Number(e.target.value) : null))) isiDaftar(); } } }, opsiLok(k));
            return h("div", { class: "kk-lokasi-baris" },
              h("button", { type: "button", class: "kk-kel", text: `Kel ${k.no}`, title: "Tampilkan di peta",
                on: { click: () => { if (k.lokasi_id && lapis[k.lokasi_id]) { peta.fitBounds(lapis[k.lokasi_id].getBounds(), { maxZoom: 18, padding: [40, 40] }); lapis[k.lokasi_id].openPopup(); } } } }),
              s2);
          }));
      }
      gambarUlang(); isiDaftar();
      const semua = L.featureGroup(Object.values(lapis));
      setTimeout(() => { peta.invalidateSize(); if (lokasi.length) peta.fitBounds(semua.getBounds(), { padding: [20, 20] }); }, 60);
      return h("div", null, kartuSet, kartuKoreksi, kartuUnggah, kartuUnduh,
        h("div", { class: "kk-lokasi-layout" }, h("div", null, petaEl,
          h("p", { class: "muted small", style: { marginTop: "6px" }, text: "Klik poligon untuk menetapkan kelompok. Hijau = sudah dipakai, kuning putus-putus = belum." })), daftar));
    }

    /* ================================================================ PETA LOKASI (seluruh dosen, hanya-baca) */
    /** Seluruh dosen (bukan penguji tamu) dan pengelola KK. Penjaga sebenarnya ada di server: private.kk_boleh_peta(). */
    function bolehPeta() {
      const { me, isAdmin, isPantau } = F();
      return isAdmin || isPantau || (me.jenis || []).includes("dosen");
    }
    const KUNCI_PETA = "sipintas.kk.periode.peta";
    /** Periode bawaan: pilihan di halaman ini, lalu periode terbaru yang belum selesai, lalu periode terbaru. */
    function periodePeta(list) {
      let id = null;
      try { id = sessionStorage.getItem(KUNCI_PETA); } catch (_) { /* abaikan */ }
      return list.find((p) => p.id === id) || list.find((p) => p.status !== "selesai" && !p.dikunci) || list[0] || null;
    }
    let petaDosen = null;   // peta Leaflet yang sedang tampil; dibuang sebelum halaman digambar ulang
    async function viewPeta() {
      if (!bolehPeta()) {
        return halamanError("Belum ada akses Peta Lokasi", "Peta lokasi Kemah Kerja hanya untuk dosen serta admin dan pemantau Kemah Kerja.",
          h("a", { class: "btn btn-primary", href: "#/", text: "Ke beranda SIPINTAS" }));
      }
      memuat();
      if (petaDosen) { petaDosen.remove(); petaDosen = null; }
      try { await gambarPeta(); }
      catch (e) {
        console.error(e);
        halamanError("Peta tidak dapat dimuat", pesanError(e), h("button", { class: "btn btn-primary", type: "button", text: "Coba lagi", on: { click: viewPeta } }));
      }
    }
    async function gambarPeta() {
      const periode = await daftarPeriode(true);   // selalu segar: admin bisa saja baru memasang set lokasi
      const aktif = periodePeta(periode);
      const kepalaPeta = (sub, kanan) => kepala("Kemah Kerja · Peta Lokasi", "Peta Lokasi Kemah Kerja", sub, kanan);
      if (!aktif) return tampil(kepalaPeta("Belum ada periode Kemah Kerja."));
      const [data, L] = await Promise.all([
        q(SP().rpc("kk_peta", { p_periode_id: aktif.id })),
        aktif.lokasi_set_id ? muatLeaflet() : null,
      ]);
      const { lokasi, tanpa_lokasi: tanpa } = data;
      const opsi = periode.filter((p) => p.lokasi_set_id || p.id === aktif.id);
      const pilih = opsi.length > 1 ? pilihPeriode(opsi, aktif, viewPeta, KUNCI_PETA) : h("span", { class: "badge dim", text: aktif.nama });
      if (!lokasi.length) {
        return tampil(kepalaPeta(null, pilih), h("div", { class: "empty", text: `Peta lokasi ${aktif.nama} belum disiapkan. ` +
          (F().isAdmin ? "Unggah atau pilih set lokasi di Admin Kemah Kerja → Lokasi (peta)." : "Peta akan tampil setelah admin Kemah Kerja memasang lokasinya.") }));
      }

      const terisi = lokasi.filter((l) => l.kelompok).length;
      const lapis = {}, baris = {};
      const petaEl = h("div", { class: "kk-peta kk-peta-dosen", role: "region", "aria-label": `Peta lokasi ${aktif.nama}` });
      const daftar = h("div", { class: "table-wrap kk-peta-daftar" }, h("table", { class: "data" },
        h("thead", null, h("tr", null, ["ID", "Lokasi", "Luas", "Kelompok", "Progres"].map((t) => h("th", { text: t })))),
        h("tbody", null, lokasi.map((l) => (baris[l.id] = h("tr", { class: "click", on: { click: () => fokus(l) } },
          h("td", { text: l.fid }),
          h("td", null, h("button", { type: "button", class: "kk-kel", title: "Tampilkan di peta", "aria-label": `Tampilkan lokasi ${l.kode} di peta` }, h("b", { text: l.kode }))),
          h("td", { class: "nowrap", text: l.luas === null ? "—" : `${fHa(l.luas)} ha` }),
          h("td", { class: "nowrap" }, l.kelompok ? h("b", { text: `Kel ${l.kelompok.no}` }) : h("span", { class: "muted", text: "Belum" })),
          h("td", null, l.kelompok ? MON.progresPeta(l.kelompok, true) : null)))))));

      function isiPopup(l) {
        const butir = (nama, isi) => [h("dt", { text: nama }), h("dd", null, isi)];
        return h("div", { class: "kk-popup" }, h("b", { text: `Lokasi ${l.kode}` }), h("dl", { class: "kv" },
          butir("ID", l.fid), butir("Luas", fLuas(l.luas)),
          butir("Kelompok", l.kelompok ? h("b", { text: l.kelompok.no }) : h("span", { class: "muted", text: "Belum ditetapkan" })),
          l.kelompok ? butir("Progres", MON.progresPeta(l.kelompok)) : null));
      }
      /** Poligon yang popup-nya terbuka ditebalkan dan barisnya disorot (gulir hanya di dalam panel daftar, bukan halaman). */
      function tandai(l, ya) {
        const tr = baris[l.id];
        lapis[l.id].setStyle({ weight: ya ? 5 : 2 });
        tr.classList.toggle("pilih", ya);
        if (!ya) return;
        lapis[l.id].bringToFront();
        const atas = tr.offsetTop - tr.parentElement.offsetTop;
        if (atas < daftar.scrollTop || tr.offsetTop + tr.offsetHeight > daftar.scrollTop + daftar.clientHeight) daftar.scrollTop = tr.offsetTop - daftar.clientHeight / 2;
      }
      function fokus(l) {
        petaEl.scrollIntoView({ block: "nearest" });   // di ponsel, daftar ada di bawah peta
        petaDosen.once("moveend", () => lapis[l.id].openPopup());
        petaDosen.fitBounds(lapis[l.id].getBounds(), { maxZoom: 17, padding: [60, 60] });
      }

      tampil(kepalaPeta(terisi ? `${lokasi.length} lokasi, ${terisi} sudah ditempati kelompok.` : `${lokasi.length} lokasi. Kelompok belum ditetapkan oleh admin Kemah Kerja.`, pilih),
        h("div", { class: "kk-peta-layout" },
          h("div", null, petaEl, h("div", { class: "kk-legenda" },
            h("span", null, h("i", { class: "ada" }), "Ditempati kelompok"), h("span", null, h("i", { class: "belum" }), "Belum ditetapkan"),
            h("span", { class: "muted", text: "Klik poligon atau baris tabel untuk rincian." }))),
          h("div", null, daftar,
            terisi && tanpa.length ? h("p", { class: "muted small kk-peta-catatan", text: `Kelompok yang lokasinya belum ditetapkan: ${tanpa.join(", ")}.` }) : null,
            terisi ? h("p", { class: "muted small kk-peta-catatan", text: "Progres: Shift 1 kerangka, Shift 2 detil, Shift 3 plotting. Klik untuk membuka progres kelompok." }) : null)));
      if (!petaEl.isConnected) return;   // pengguna sudah pindah halaman saat data dimuat

      petaDosen = petaDasar(L, petaEl);
      lokasi.forEach((l) => {
        const label = h("span", null, l.kode, l.kelompok ? h("small", { text: `Kel ${l.kelompok.no}` }) : null);
        lapis[l.id] = L.geoJSON(l.geom, { style: l.kelompok ? GAYA_LOKASI.ada : GAYA_LOKASI.belum })
          .bindTooltip(label, { permanent: true, direction: "center", className: "kk-label" + (l.kelompok ? " ok" : "") })
          .bindPopup(() => isiPopup(l), { minWidth: 230 })
          .on("popupopen", () => tandai(l, true)).on("popupclose", () => tandai(l, false))
          .addTo(petaDosen);
      });
      /** Bila lebih dari separuh poligon tampak lebih kecil dari labelnya, label hanya memuat kode lokasi agar tidak bertumpuk. */
      function aturLabel() {
        const kecil = lokasi.filter((l) => {
          const b = lapis[l.id].getBounds(), p = petaDosen.latLngToLayerPoint(b.getNorthWest()), r = petaDosen.latLngToLayerPoint(b.getSouthEast());
          return r.x - p.x < 42 || r.y - p.y < 32;
        }).length;
        petaEl.classList.toggle("ringkas", kecil > lokasi.length / 2);
        lokasi.forEach((l) => lapis[l.id].getTooltip().update());   // lebar label berubah → posisi tengah dihitung ulang
      }
      petaDosen.fitBounds(L.featureGroup(Object.values(lapis)).getBounds(), { padding: [24, 24], animate: false });
      aturLabel();
      petaDosen.on("zoomend", aturLabel);
    }

    /* ================================================================ HUB & ROUTER */
    async function jumlahMenunggu() {
      const rows = await q(SP().from("v_kk_kartu").select("status,periode_dikunci,dibuka"));
      return rows.filter(perluDinilai).length;
    }
    const MON = window.SipintasKKMonitoring(api, { KR, isiUlang, stK, daftarPeriode, pilihPeriode, periodePeta, KUNCI_PETA, bolehPeta, formDialog, unduhCsv, petaLokasiDialog, badgePolut,
      setUbah: (ya) => { dirty = ya; } });
    async function route(s, params) {
      if (!s.length) return viewBeranda();
      if (s[0] === "nilai" && s[1]) return viewNilai(s[1]);
      if (s[0] === "polut" && s[1]) return viewPolut(s[1], params);
      if (s[0] === "peta") return viewPeta();
      if (s[0] === "monitoring") return MON.route(s.slice(1), params);
      if (s[0] === "rekap") return viewRekap();
      if (s[0] === "admin") return viewAdmin();
      return halamanError("Halaman tidak ditemukan", "Alamat yang Anda buka tidak tersedia.", h("a", { class: "btn btn-primary", href: KR(), text: "Ke Kemah Kerja" }));
    }
    return { route, jumlahMenunggu, bolehPeta, sedangMengubah: () => dirty, batalUbah: () => { dirty = false; } };
  };
})();
