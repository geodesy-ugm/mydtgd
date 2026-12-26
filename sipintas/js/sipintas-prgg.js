/* ==========================================================================
   SIPINTAS v2 — Modul PRGG (Proyek Rekayasa Geodesi-Geomatika, Supabase)
   --------------------------------------------------------------------------
   * Dipanggil oleh sipintas.js (rute #/prgg…) dengan objek bantu `api`.
   * Satu periode (angkatan) = satu daftar kelompok yang dipakai bersama oleh
     mata kuliah PRGG I (semester 7) dan PRGG II (semester 8). Masing-masing
     punya penilaian, rubrik/PI, nilai akhir & huruf sendiri (tidak digabung).
     Periode lama (2025/2026) berisi satu mata kuliah "PRGG".
   * Per mata kuliah: Pembimbing 50% · Penguji 1 25% · Penguji 2 25%, skor 0–100
     per mahasiswa untuk 11 CPMK.
   * CSV kelompok: kelompok, nim, nama, email, judul. Pembimbing & penguji diatur
     di tab "Atur penilai"; tautan dokumen diisi di sistem (admin/pembimbing).
   * Rekap & capaian lewat RPC (prgg_rekap / prgg_capaian) → tetap cepat walau
     datanya bertahun-tahun. Keamanan ada di database (RLS + RPC).
   * DOM dibangun dengan textContent (tanpa innerHTML untuk data).
   ========================================================================== */
(function () {
  "use strict";
  /** Tanggal "YYYY-MM-DD" menurut jam perangkat (WIB), bukan UTC: toISOString() mundur sehari sebelum 07.00 WIB. */
  const tglLokal = (ms = Date.now()) => { const d = new Date(ms); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`; };

  window.SipintasPRGG = function buatModulPRGG(api) {
    const { h, $, $$, toast, dialog, pesanError, tampil, memuat, halamanError, kepala, kembali, pager, potong, f2, tgl, q, SP } = api;
    const KR = (p = "") => "#/prgg" + p;
    const F = () => api.flags();              // { isAdmin, isPantau, isDosen, lvl, me }
    const PERAN_SINGKAT = { pembimbing: "Pembimbing", penguji1: "Penguji 1", penguji2: "Penguji 2" };
    const singkat = (k) => PERAN_SINGKAT[k.kode || k] || (k.nama || k);
    const STATUS = { belum: ["Belum dinilai", "bad"], draf: ["Draf tersimpan", "warn"], final: ["Nilai terkirim", "ok"] };
    const STATUS_PERIODE = { persiapan: "Persiapan", berjalan: "Berjalan", selesai: "Selesai" };
    const LEVEL = ["Sangat baik · 80–100", "Baik · 70–79", "Cukup · 60–69", "Kurang · < 60"];
    const TAUTAN = [["link_proposal", "Proposal"], ["link_lap_pendahuluan", "Lap. pendahuluan"], ["link_lap_antara", "Lap. antara"],
      ["link_lap_akhir", "Lap. akhir"], ["link_poster", "Poster"], ["link_produk", "Produk"]];
    const state = {};
    const isiUlang = (el, ...n) => el.replaceChildren(...n.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));
    const stK = (nama, awal) => (state[nama] ||= (typeof awal === "function" ? awal() : { ...awal }));
    const httpOk = (v) => /^https?:\/\/\S+$/i.test(String(v || "").trim());
    let dirty = false;
    window.addEventListener("beforeunload", (e) => { if (dirty) { e.preventDefault(); e.returnValue = ""; } });

    /* ------------------------------------------------------------ data bersama */
    let periodeCache = null;
    async function daftarPeriode(segarkan = false) {
      if (!periodeCache || segarkan) {
        periodeCache = await q(SP().from("prgg_periode").select("id,kode,nama,status,dikunci,semester,tanggal_mulai,tanggal_selesai,catatan,sumber").order("kode", { ascending: false }));
      }
      return periodeCache;
    }
    function periodeAktif(list) {
      let id = null;
      try { id = sessionStorage.getItem("sipintas.prgg.periode"); } catch (_) { /* abaikan */ }
      return list.find((p) => p.id === id) || list.find((p) => p.status === "berjalan") || list[0] || null;
    }
    function simpanPeriode(id) { try { sessionStorage.setItem("sipintas.prgg.periode", id); } catch (_) { /* abaikan */ } }
    function pilihPeriode(list, aktif, onChange) {
      return h("select", { class: "input", "aria-label": "Periode PRGG", style: { width: "auto", minWidth: "200px" },
        on: { change: (e) => { simpanPeriode(e.target.value); onChange(); } } },
        list.map((p) => h("option", { value: p.id, selected: aktif && p.id === aktif.id,
          text: `${p.nama}${p.dikunci ? " · dikunci" : p.status === "berjalan" ? " · berjalan" : ""}` })));
    }
    const mkPeriode = (periodeId) => q(SP().from("prgg_mk").select("id,periode_id,kode,nama,urutan,semester_ke").eq("periode_id", periodeId).order("urutan"));
    /** Mata kuliah terpilih (PRGG I / PRGG II) — diingat per sesi berdasarkan kode. */
    function mkAktif(list) {
      let kode = null;
      try { kode = sessionStorage.getItem("sipintas.prgg.mk"); } catch (_) { /* abaikan */ }
      return list.find((m) => m.kode === kode) || list[0] || null;
    }
    function simpanMk(kode) { try { sessionStorage.setItem("sipintas.prgg.mk", kode); } catch (_) { /* abaikan */ } }
    /** Tombol segmen PRGG I | PRGG II. */
    function pilihMk(list, aktif, onChange) {
      if (list.length < 2) return aktif ? h("span", { class: "badge dim", text: aktif.nama }) : null;
      return h("div", { class: "prgg-mk", role: "group", "aria-label": "Mata kuliah" }, list.map((m) =>
        h("button", { type: "button", class: aktif && m.id === aktif.id ? "active" : "", "aria-pressed": String(!!aktif && m.id === aktif.id),
          title: m.semester_ke ? `Semester ${m.semester_ke}` : "", on: { click: () => { simpanMk(m.kode); onChange(m); } } }, m.nama)));
    }
    const komponenPeriode = (periodeId) => q(SP().from("v_prgg_komponen").select("*").eq("periode_id", periodeId).order("mk_urutan").order("urutan"));
    const butirMk = (mkId) => q(SP().from("prgg_butir").select("id,no,pi,clo,uraian,rubrik,bobot").eq("mk_id", mkId).order("no"));
    const badgeStatus = (s) => h("span", { class: "badge " + STATUS[s][1], text: STATUS[s][0] });
    const labelPeran = (x) => `${x.mk_nama ? x.mk_nama + " · " : ""}${x.peran_penilai || singkat(x.komponen_kode || x.kode)}`;
    /** Chip tautan dokumen kelompok (hanya http/https; DB juga memeriksa). */
    function tautanKelompok(k, kosong = "Belum ada tautan dokumen.") {
      const ada = TAUTAN.filter(([kol]) => k && httpOk(k[kol]));
      if (!ada.length) return h("span", { class: "muted small", text: kosong });
      return h("div", { class: "prgg-links" }, ada.map(([kol, l]) =>
        h("a", { href: k[kol], target: "_blank", rel: "noopener noreferrer", title: k[kol], text: l })));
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
        return halamanError("Belum ada akses PRGG", "Akun Anda tidak memiliki peran pembimbing/penguji, admin, atau pemantau PRGG.",
          h("a", { class: "btn btn-primary", href: "#/", text: "Ke beranda SIPINTAS" }));
      }
      memuat();
      let [periode, kartu] = await Promise.all([daftarPeriode(), q(SP().from("v_prgg_kartu").select("*"))]);
      // periode baru dibuat admin sejak halaman dibuka → segarkan daftar periode
      if (kartu.some((k) => !periode.some((p) => p.id === k.periode_id))) periode = await daftarPeriode(true);
      const adaKartu = periode.filter((p) => kartu.some((k) => k.periode_id === p.id));
      const aktif = periodeAktif(adaKartu.length ? adaKartu : periode);
      const rowsPer = kartu.filter((k) => aktif && k.periode_id === aktif.id);
      const s = stK("beranda", { tab: "", page: 1, size: 9 });
      // mata kuliah yang punya kartu (PRGG I / PRGG II)
      const mks = [];
      rowsPer.forEach((r) => { if (!mks.find((m) => m.id === r.mk_id)) mks.push({ id: r.mk_id, kode: r.mk_kode, nama: r.mk_nama, urutan: r.mk_urutan }); });
      mks.sort((a, b) => a.urutan - b.urutan);
      const perluSemua = rowsPer.filter((r) => r.status !== "final" && !r.periode_dikunci);
      let mk = mkAktif(mks);
      if (mk && !perluSemua.some((r) => r.mk_id === mk.id)) mk = mks.find((m) => perluSemua.some((r) => r.mk_id === m.id)) || mk;
      const rows = rowsPer.filter((r) => mk && r.mk_id === mk.id).sort((a, b) => a.komponen_urutan - b.komponen_urutan || a.kelompok_no - b.kelompok_no);
      const komp = [];
      rows.forEach((r) => { if (!komp.find((k) => k.kode === r.komponen_kode)) komp.push({ kode: r.komponen_kode, nama: r.peran_penilai || singkat(r.komponen_kode), urutan: r.komponen_urutan }); });
      const perlu = rows.filter((r) => r.status !== "final" && !r.periode_dikunci);
      if (!komp.find((k) => k.kode === s.tab)) s.tab = (komp.find((k) => perlu.some((r) => r.komponen_kode === k.kode)) || komp[0] || {}).kode || "";

      const head = kepala("PRGG · Penilaian Saya", "Penilaian Proyek Rekayasa",
        !rowsPer.length ? "Belum ada kelompok PRGG yang ditugaskan kepada Anda pada periode ini."
          : perluSemua.length ? `Ada ${perluSemua.length} penilaian kelompok yang menunggu Anda.` : "Semua penilaian Anda sudah terkirim. Terima kasih!",
        h("div", { class: "actions" }, pilihMk(mks, mk, () => { s.page = 1; s.tab = ""; viewBeranda(); }),
          adaKartu.length > 1 ? pilihPeriode(adaKartu, aktif, viewBeranda) : (aktif ? h("span", { class: "badge dim", text: aktif.nama }) : null)));
      const hitung = (st) => rows.filter((r) => r.status === st).length;
      const stats = h("div", { class: "stats" },
        h("div", { class: "stat warn" }, h("b", { text: hitung("belum") }), h("span", { text: "Belum dinilai" })),
        h("div", { class: "stat" }, h("b", { text: hitung("draf") }), h("span", { text: "Draf tersimpan" })),
        h("div", { class: "stat" }, h("b", { text: hitung("final") }), h("span", { text: "Nilai terkirim" })),
        h("div", { class: "stat" }, h("b", { text: new Set(rows.map((r) => r.kelompok_id)).size }), h("span", { text: "Kelompok" + (mk ? " · " + mk.nama : "") })));
      const isi = h("div");
      const tabs = h("div", { class: "tabs", role: "tablist" }, komp.map((k) => {
        const n = rows.filter((r) => r.komponen_kode === k.kode).length;
        const nPerlu = perlu.filter((r) => r.komponen_kode === k.kode).length;
        return h("button", { type: "button", role: "tab", class: s.tab === k.kode ? "active" : "", "aria-selected": String(s.tab === k.kode), dataset: { k: k.kode },
          on: { click: () => { s.tab = k.kode; s.page = 1; $$(".tabs button").forEach((b) => { const on = b.dataset.k === k.kode; b.classList.toggle("active", on); b.setAttribute("aria-selected", String(on)); }); isiTab(); } } },
          "Sebagai " + k.nama, h("span", { class: "count" + (nPerlu ? " warn" : ""), text: nPerlu ? `${nPerlu}/${n}` : n }));
      }));
      function isiTab() {
        const list = rows.filter((r) => r.komponen_kode === s.tab);
        if (!list.length) return isiUlang(isi, h("div", { class: "empty", text: "Tidak ada kelompok yang ditugaskan kepada Anda." }));
        isiUlang(isi, h("div", { class: "grid grid-2" }, potong(list, s).map(kartuKelompok)),
          list.length > s.size ? pager(list.length, s, isiTab, [9, 18, 36]) : null);
      }
      const lain = (isAdmin || isPantau) ? h("p", { class: "muted small", style: { marginTop: "18px" } }, "Anda juga dapat membuka ",
        isPantau ? h("a", { href: KR("/rekap"), text: "rekap nilai" }) : null, isPantau && isAdmin ? " dan " : "",
        isAdmin ? h("a", { href: KR("/admin"), text: "halaman admin PRGG" }) : null, ".") : null;
      const lainMk = mks.filter((m) => mk && m.id !== mk.id && perluSemua.some((r) => r.mk_id === m.id));
      tampil(head, aktif && aktif.dikunci ? h("div", { class: "notice info", text: "Periode ini sudah dikunci; nilai hanya dapat dilihat." }) : null,
        lainMk.length ? h("div", { class: "notice warn", text: `${lainMk.map((m) => m.nama).join(", ")} juga punya penilaian yang menunggu — pilih di kanan atas.` }) : null,
        stats, komp.length > 1 ? tabs : null, isi, lain);
      if (komp.length) isiTab(); else isiUlang(isi, h("div", { class: "empty", text: "Belum ada kelompok yang ditugaskan kepada Anda." }));
    }

    function kartuKelompok(r) {
      const sk = { belum: "todo", draf: "draft", final: "done" }[r.status];
      const total = r.jumlah_anggota * r.jumlah_butir;
      const terkunci = r.periode_dikunci || r.dikunci;
      return h("article", { class: `card exam kk-card prgg-card s-${sk}` },
        h("div", { class: "exam-top" }, badgeStatus(r.status), h("span", { class: "badge dim", text: labelPeran(r) })),
        h("div", null, h("h3", { text: `Kelompok ${r.kelompok_no}` }),
          h("p", { class: "prgg-judul", title: r.judul || "", text: r.judul || "Judul topik belum diisi" })),
        h("ol", { class: "kk-anggota" }, (r.anggota || []).map((a) => h("li", { class: a.status === "mundur" ? "mundur" : "" },
          h("span", { text: a.nama }), h("small", { text: a.nim + (a.status === "mundur" ? " · mundur" : "") })))),
        h("div", { class: "meta" },
          r.komponen_kode !== "pembimbing" ? h("span", null, "Pembimbing: ", h("b", { text: r.pembimbing || "—" })) : null,
          h("span", null, "Tanggal: ", h("b", { text: tgl(r.tanggal) }))),
        tautanKelompok(r),
        h("div", { class: "split" },
          h("span", { class: "kk-bar", title: `${r.jumlah_terisi} dari ${total} skor terisi` },
            h("i", { style: { width: (total ? Math.round(100 * r.jumlah_terisi / total) : 0) + "%" } }), h("span", { text: `${r.jumlah_terisi}/${total} skor` })),
          h("a", { class: "btn btn-sm " + (terkunci ? "btn-outline" : "btn-primary"), href: KR(`/nilai/${r.id}`),
            text: terkunci ? "Lihat nilai" : r.status === "belum" ? "Lakukan penilaian" : "Lanjutkan draf" })));
    }

    /* ================================================================ JUDUL & TAUTAN */
    /** Judul (sama untuk semua mata kuliah) + tautan dokumen mata kuliah `mk` (dari formulir penilaian). */
    async function ubahKelompokDialog(kel, mk, tautan, multiMk, onSimpan) {
      const fJudul = h("textarea", { class: "input", rows: 2, value: kel.judul || "", maxlength: 500 });
      const fLink = Object.fromEntries(TAUTAN.map(([kol]) => [kol, h("input", { class: "input", type: "url", placeholder: "https://drive.google.com/…", value: (tautan || {})[kol] || "" })]));
      const ok = await formDialog(`Judul & tautan · Kelompok ${kel.no}`,
        (multiMk ? `Judul berlaku untuk PRGG I dan PRGG II; tautan di bawah khusus ${mk.nama}. ` : "") + "Tautan harus diawali https://. Kosongkan untuk menghapus.",
        [[multiMk ? "Judul topik (PRGG I & II)" : "Judul topik PRGG", fJudul, true], ...TAUTAN.map(([kol, l]) => [`${l} · ${mk.nama}`, fLink[kol]])], "Simpan",
        () => {
          const salah = TAUTAN.find(([kol]) => fLink[kol].value.trim() && !httpOk(fLink[kol].value));
          if (salah) { toast(`Tautan ${salah[1]} harus diawali http:// atau https://`, "bad"); return false; }
          return true;
        });
      if (!ok) return false;
      const data = {};
      if (fJudul.value.trim() !== (kel.judul || "")) data.judul = fJudul.value.trim();
      TAUTAN.forEach(([kol]) => { const v = fLink[kol].value.trim(); if (v !== ((tautan || {})[kol] || "")) data[kol] = v; });
      if (!Object.keys(data).length) return false;
      try {
        await q(SP().rpc("prgg_simpan_kelompok", { p_kelompok_id: kel.id, p_data: data, p_mk_id: mk.id }));
        toast("Judul & tautan disimpan.", "ok"); onSimpan && onSimpan(); return true;
      } catch (e) { toast(pesanError(e), "bad"); return false; }
    }

    /* ================================================================ FORMULIR NILAI KELOMPOK */
    async function viewNilai(penilaianId) {
      memuat();
      const { isAdmin, me } = F();
      const pen = (await q(SP().from("v_prgg_penilaian").select("*").eq("id", penilaianId)))[0];
      if (!pen) return halamanError("Penilaian tidak ditemukan", "Data ini tidak ada atau Anda tidak memiliki akses.", h("a", { class: "btn btn-primary", href: KR(), text: "Kembali" }));
      const milikSaya = pen.penilai_id === me.orang_id;
      const modeAdmin = !milikSaya;
      if (modeAdmin && !isAdmin && !F().isPantau) return halamanError("Tidak diizinkan", "Anda bukan penilai kelompok ini untuk peran tersebut.");
      const [butir, anggota, nilai, periode, kelRows, tim, kompRows, tautanRows, mkRows] = await Promise.all([
        butirMk(pen.mk_id),
        q(SP().from("v_prgg_anggota").select("mahasiswa_id,nim,nama,status,urutan").eq("kelompok_id", pen.kelompok_id).order("urutan")),
        q(SP().from("prgg_nilai").select("mahasiswa_id,butir_id,skor").eq("penilaian_id", penilaianId)),
        q(SP().from("prgg_periode").select("id,nama,dikunci").eq("id", pen.periode_id).single()),
        q(SP().from("prgg_kelompok").select("*").eq("id", pen.kelompok_id)),
        q(SP().from("v_prgg_penilaian").select("mk_id,komponen_kode,komponen_urutan,peran_penilai,penilai_nama,penilai_id").eq("kelompok_id", pen.kelompok_id).eq("mk_id", pen.mk_id).order("komponen_urutan")),
        q(SP().from("v_prgg_komponen").select("bobot,petunjuk,nama").eq("id", pen.komponen_id)),
        q(SP().from("prgg_tautan").select("*").eq("kelompok_id", pen.kelompok_id).eq("mk_id", pen.mk_id)),
        q(SP().from("prgg_mk").select("id").eq("periode_id", pen.periode_id)),
      ]);
      const tautan = tautanRows[0] || {};
      const kel = kelRows[0] || { id: pen.kelompok_id, no: pen.kelompok_no, judul: pen.judul };
      const komp = kompRows[0] || {};
      const bisaUbah = !periode.dikunci && !pen.dikunci && (milikSaya ? pen.dibuka : isAdmin);
      const pembimbingSaya = tim.some((t) => t.komponen_kode === "pembimbing" && t.penilai_id === me.orang_id);
      const bisaUbahKel = !periode.dikunci && (isAdmin || pembimbingSaya);
      const kembaliKe = modeAdmin ? KR("/admin") : KR();
      const lama = {};
      nilai.forEach((n) => { lama[n.mahasiswa_id + "|" + n.butir_id] = n.skor; });
      const aktif = anggota.filter((a) => a.status === "aktif");
      const sumBobot = butir.reduce((a, b) => a + Number(b.bobot), 0);
      dirty = false;

      // --- matriks: baris = CPMK, kolom = mahasiswa
      const inp = {};
      const kolNilai = {}, kolKontrib = {};
      const thMhs = anggota.map((a, i) => h("th", { class: "kk-mhs" + (a.status !== "aktif" ? " mundur" : ""), scope: "col" },
        h("span", { class: "kk-idx", text: `Mhs ${i + 1}` }), h("b", { text: a.nama }), h("small", { text: a.nim + (a.status !== "aktif" ? " · mundur" : "") })));
      const barisButir = butir.map((b) => {
        const rub = Array.isArray(b.rubrik) && b.rubrik.length ? h("details", { class: "kk-rubrik" }, h("summary", { text: "Lihat rubrik" }),
          h("ul", null, b.rubrik.map((t, i) => h("li", null, h("b", { text: LEVEL[i] || "" }), h("span", { text: t }))))) : null;
        const sel = anggota.map((a) => {
          if (a.status !== "aktif") return h("td", { class: "kk-cell mundur", text: "—" });
          const k = a.mahasiswa_id + "|" + b.id;
          const el = h("input", { class: "input", type: "number", inputmode: "decimal", min: "0", max: "100", step: "0.01",
            value: lama[k] ?? "", readOnly: !bisaUbah, "aria-label": `Skor CPMK ${b.no} untuk ${a.nama}`,
            on: { input: () => { dirty = true; hitung(); }, keydown: (e) => pindahFokus(e, b, a) } });
          inp[k] = el;
          return h("td", { class: "kk-cell" }, el);
        });
        const samakan = bisaUbah && aktif.length > 1 ? h("button", { type: "button", class: "btn btn-ghost btn-sm kk-same", title: "Salin skor pertama yang terisi ke semua anggota",
          text: "Samakan", on: { click: () => {
            const src = aktif.map((a) => inp[a.mahasiswa_id + "|" + b.id].value).find((v) => v !== "");
            if (src === undefined) return toast("Isi dulu skor salah satu mahasiswa pada baris ini.");
            aktif.forEach((a) => { inp[a.mahasiswa_id + "|" + b.id].value = src; }); dirty = true; hitung();
          } } }) : null;
        const [cpmk, ...sisa] = String(b.clo || "").split(":");
        return h("tr", null,
          h("th", { class: "kk-butir", scope: "row" },
            h("div", { class: "kk-butir-head" }, h("span", { class: "badge", text: sisa.length ? cpmk.trim() : "CPMK-" + b.no }),
              b.pi ? h("span", { class: "muted small", text: "PI " + b.pi.replace(/,/g, ", ") }) : null, samakan),
            h("div", { class: "kk-uraian", text: b.uraian }),
            sisa.length ? h("div", { class: "muted small", text: sisa.join(":").trim() }) : null, rub),
          sel);
      });
      const kakiNilai = h("tr", { class: "kk-foot" }, h("th", { scope: "row", text: "Nilai peran (rerata, 0–100)" }),
        anggota.map((a) => { const el = h("b", { text: "—" }); kolNilai[a.mahasiswa_id] = el; return h("td", { class: "num" }, el); }));
      const kakiKontrib = h("tr", { class: "kk-foot" }, h("th", { scope: "row", text: `Kontribusi ke nilai ${pen.mk_nama} (bobot ${Number(komp.bobot || 0)}%)` }),
        anggota.map((a) => { const el = h("span", { text: "—" }); kolKontrib[a.mahasiswa_id] = el; return h("td", { class: "num small" }, el); }));
      const terisiEl = h("b", { text: "—" });

      function pindahFokus(e, b, a) {
        if (e.key !== "Enter") return;
        e.preventDefault();
        const bi = butir.indexOf(b), ai = aktif.indexOf(a);
        const next = e.shiftKey ? (butir[bi - 1] ? [butir[bi - 1], a] : null) : (butir[bi + 1] ? [butir[bi + 1], a] : aktif[ai + 1] ? [butir[0], aktif[ai + 1]] : null);
        if (next) inp[next[1].mahasiswa_id + "|" + next[0].id].focus();
      }
      function bacaSkor() {
        let terisi = 0, salah = 0;
        const skor = {};
        aktif.forEach((a) => {
          const m = {}; let sb = 0, sw = 0, n = 0;
          butir.forEach((b) => {
            const el = inp[a.mahasiswa_id + "|" + b.id];
            const raw = el.value.trim().replace(",", ".");
            const v = raw === "" ? null : Number(raw);
            const ok = v === null || (Number.isFinite(v) && v >= 0 && v <= 100);
            el.classList.toggle("invalid", !ok);
            if (!ok) salah++;
            m[b.id] = ok ? v : null;
            if (v !== null && ok) { terisi++; n++; sb += Number(b.bobot) * v; sw += Number(b.bobot); }
          });
          skor[a.mahasiswa_id] = m;
          const lengkap = n === butir.length;
          kolNilai[a.mahasiswa_id].textContent = sw ? f2(sb / sw) + (lengkap ? "" : "*") : "—";
          kolKontrib[a.mahasiswa_id].textContent = lengkap ? f2(Number(komp.bobot) * (sb / sumBobot) / 100) : "—";
        });
        return { skor, terisi, total: aktif.length * butir.length, salah };
      }
      function hitung() { const r = bacaSkor(); terisiEl.textContent = `${r.terisi}/${r.total}`; return r; }

      const fTanggal = h("input", { class: "input", type: "date", value: pen.tanggal || "", readOnly: !bisaUbah, style: { maxWidth: "200px" } });
      async function kirim(final) {
        const r = hitung();
        if (r.salah) return toast("Ada skor di luar 0–100. Perbaiki kotak yang berwarna merah.", "bad");
        if (final && r.terisi < r.total) return toast(`Masih ada ${r.total - r.terisi} skor kosong. Lengkapi semua CPMK untuk semua anggota.`, "bad");
        if (!final && r.terisi === 0 && !nilai.length) return toast("Belum ada skor yang diisi.");
        if (final) {
          const ok = await dialog({ title: "Kirim & kunci nilai kelompok?",
            body: `Nilai ${labelPeran(pen)} untuk Kelompok ${pen.kelompok_no} (${aktif.length} mahasiswa) akan dikirim dan dikunci. Perubahan setelah ini memerlukan bantuan admin PRGG.`,
            ok: "Ya, kirim nilai" });
          if (!ok) return;
        }
        try {
          btns.forEach((b) => (b.disabled = true));
          await q(SP().rpc("prgg_kirim_nilai", { p_penilaian_id: penilaianId, p_skor: r.skor, p_final: final, p_tanggal: fTanggal.value || null }));
          dirty = false;
          toast(final ? "Nilai kelompok terkirim dan dikunci." : "Draf tersimpan.", "ok");
          if (final) location.hash = kembaliKe; else viewNilai(penilaianId);
        } catch (e) { toast(pesanError(e), "bad"); btns.forEach((b) => (b.disabled = false)); }
      }
      async function bukaKunci() {
        const alasan = await dialog({ title: "Buka kunci nilai?", body: `Nilai ${labelPeran(pen)} Kelompok ${pen.kelompok_no} akan dapat diubah lagi.`,
          ok: "Buka kunci", danger: true, input: { label: "Alasan (wajib, tercatat)", required: true } });
        if (!alasan) return;
        try { await q(SP().rpc("prgg_buka_kunci", { p_penilaian_id: penilaianId, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); viewNilai(penilaianId); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      const btnDraf = h("button", { class: "btn btn-outline", type: "button", text: "Simpan draf", on: { click: () => kirim(false) } });
      const btnKirim = h("button", { class: "btn btn-primary", type: "button", text: "Kirim & kunci nilai", on: { click: () => kirim(true) } });
      const btnCetak = h("button", { class: "btn btn-ghost", type: "button", text: "Cetak", on: { click: () => window.print() } });
      const btns = [btnDraf, btnKirim];
      const status = periode.dikunci ? h("div", { class: "notice info", text: "Periode PRGG ini sudah dikunci; nilai hanya dapat dilihat." })
        : pen.dikunci ? h("div", { class: "notice ok" }, `Nilai sudah terkirim dan terkunci${pen.dikirim_at ? " pada " + tgl(pen.dikirim_at.slice(0, 10)) : ""}.`,
            isAdmin ? h("button", { class: "btn btn-sm btn-danger", type: "button", style: { marginLeft: "auto" }, text: "Buka kunci", on: { click: bukaKunci } }) : " Hubungi admin PRGG bila perlu koreksi.")
          : !bisaUbah ? h("div", { class: "notice warn", text: milikSaya ? `Penilaian ${pen.mk_nama} untuk peran ini belum dibuka oleh admin.` : "Hanya admin PRGG yang dapat mengisi nilai atas nama penilai." })
            : pen.status === "draf" ? h("div", { class: "notice info", text: "Draf tersimpan. Lengkapi lalu kirim untuk mengunci nilai." }) : null;
      const catatan = pen.catatan ? h("div", { class: "notice warn", style: { whiteSpace: "pre-wrap" }, text: pen.catatan }) : null;

      tampil(
        kembali(kembaliKe, modeAdmin ? "Kembali ke admin PRGG" : "Kembali ke daftar penilaian"),
        kepala(`${pen.mk_nama} · ${pen.peran_penilai || singkat(pen.komponen_kode)}`, `Kelompok ${pen.kelompok_no}`,
          `${periode.nama} · ${pen.peran_penilai || "Penilai"}: ${pen.penilai_nama || "—"}`,
          modeAdmin && bisaUbah ? h("span", { class: "mode-admin", text: "Mode admin: input atas nama penilai" }) : null),
        h("div", { class: "card" },
          h("dl", { class: "kv" },
            h("dt", { text: "Mata kuliah" }), h("dd", null, h("span", { class: "badge", text: pen.mk_nama })),
            h("dt", { text: "Judul topik" }), h("dd", null, h("span", { class: "prgg-judul-full", text: kel.judul || "— belum diisi —" }),
              bisaUbahKel ? h("button", { class: "btn btn-ghost btn-sm", type: "button", style: { marginLeft: "8px" }, text: "Ubah judul & tautan",
                on: { click: async () => { if (await ubahKelompokDialog(kel, { id: pen.mk_id, nama: pen.mk_nama }, tautan, mkRows.length > 1)) viewNilai(penilaianId); } } }) : null),
            h("dt", { text: "Tim penilai" }), h("dd", null, h("div", { class: "prgg-tim" }, tim.map((t) =>
              h("span", { class: t.penilai_id === me.orang_id ? "saya" : "" }, h("small", { text: t.peran_penilai || singkat(t.komponen_kode) }), h("b", { text: t.penilai_nama || "—" }))))),
            h("dt", { text: mkRows.length > 1 ? `Dokumen ${pen.mk_nama}` : "Dokumen" }), h("dd", null, tautanKelompok(tautan)),
            h("dt", { text: "Anggota" }), h("dd", { text: `${aktif.length} mahasiswa aktif${anggota.length > aktif.length ? ` (${anggota.length - aktif.length} mundur)` : ""}` }),
            h("dt", { text: "Tanggal penilaian" }), h("dd", null, bisaUbah ? fTanggal : tgl(pen.tanggal)),
            h("dt", { text: "Bobot peran" }), h("dd", { text: `${Number(komp.bobot || 0)}% dari nilai akhir ${pen.mk_nama} (Pembimbing 50% · Penguji 1 25% · Penguji 2 25%)` }),
            h("dt", { text: "Skala" }), h("dd", { text: `Setiap CPMK 0–100 (Sangat baik 80–100 · Baik 70–79 · Cukup 60–69 · Kurang < 60). Nilai peran = rerata ${butir.length} CPMK.` }))),
        h("div", { style: { marginTop: "16px" } }, status, catatan),
        bisaUbah ? h("p", { class: "muted small", style: { margin: "0 0 8px" }, text: "Tips: Enter pindah ke CPMK berikutnya; tombol “Samakan” menyalin skor ke semua anggota pada baris itu." }) : null,
        h("div", { class: "table-wrap kk-wrap" }, h("table", { class: "kk-matrix" },
          h("thead", null, h("tr", null, h("th", { class: "kk-butir", scope: "col", text: "Capaian pembelajaran (CPMK)" }), thMhs)),
          h("tbody", null, barisButir),
          h("tfoot", null, kakiNilai, kakiKontrib))),
        h("p", { class: "muted small", style: { marginTop: "6px" }, text: "* nilai sementara (belum semua CPMK terisi)." }),
        h("div", { class: "scorebar" },
          h("span", { class: "total" }, "Skor terisi:", terisiEl),
          h("div", { class: "actions" }, btnCetak, bisaUbah ? btnDraf : null, bisaUbah ? btnKirim : null)),
        kartuBimbinganDosen(pen.kelompok_id));
      hitung();
    }

    /* ================================================================ REKAP (RPC prgg_rekap, satu mata kuliah) */
    async function viewRekap() {
      const { isPantau, isDosen, lvl } = F();
      if (!isPantau && isDosen) return viewRekapSaya();      // dosen biasa: hanya kelompok yang ia bimbing/uji
      if (!isPantau) return halamanError("Tidak diizinkan", "Rekap nilai hanya untuk dosen penilai, admin, dan pemantau PRGG.");
      memuat();
      const periode = await daftarPeriode();
      const aktif = periodeAktif(periode);
      if (!aktif) return halamanError("Belum ada periode", "Belum ada periode PRGG.");
      const mks = await mkPeriode(aktif.id);
      const mk = mkAktif(mks);
      if (!mk) return halamanError("Belum ada mata kuliah", "Periode ini belum punya mata kuliah PRGG.");
      const [kompAll, rekap] = await Promise.all([komponenPeriode(aktif.id), q(SP().rpc("prgg_rekap", { p_mk_id: mk.id }))]);
      const komp = kompAll.filter((k) => k.mk_id === mk.id);
      const fr = stK("rekap:" + mk.id, { tab: "nilai", cari: "", kel: "", lengkap: "", urut: "kelompok", page: 1, size: 50 });
      const data = rekap;
      const huruf = {};
      data.forEach((r) => { if (r.huruf) huruf[r.huruf] = (huruf[r.huruf] || 0) + 1; });
      const nilaiK = (r, k) => (r.komponen && r.komponen[k.kode]) || {};

      const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
      function saring() {
        const c = fr.cari.toLowerCase();
        const rows = data.filter((r) => (!c || [r.nama, r.nim, r.judul, r.pembimbing_nama, r.pembimbing_kode, "kelompok " + r.kelompok_no].some((x) => String(x || "").toLowerCase().includes(c)))
          && (!fr.kel || String(r.kelompok_no) === fr.kel)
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
          h("td", { class: "kk-nama" }, h("div", { text: r.nama }), r.status !== "aktif" ? h("span", { class: "badge dim", text: "mundur" }) : null),
          h("td", { class: "nowrap small", title: r.pembimbing_nama || "", text: r.pembimbing_kode || "—" }),
          komp.map((k) => { const x = nilaiK(r, k); return h("td", { class: "num" + (x.final ? "" : " kk-draf"), title: x.final ? "" : "belum final", text: x.terisi ? f2(x.nilai) : "—" }); }),
          h("td", { class: "num", text: r.nilai_akhir === null ? "—" : f2(r.nilai_akhir) }),
          h("td", null, r.huruf ? h("span", { class: "badge " + (r.semua_final ? "ok" : "warn"), text: r.huruf })
            : h("span", { class: "badge dim", text: r.status !== "aktif" ? "Mundur" : "Belum lengkap" })))));
        isiUlang(pagerBox, pager(rows.length, fr, isiTabel, [25, 50, 100, 200]));
      }
      async function detail(r) {
        dialog({ title: `${r.nama} · Kelompok ${r.kelompok_no}`, body: null, ok: "Tutup" });
        const body = $("#dialog .dlg-body");
        $("#dialog .dlg-foot .btn-outline").hidden = true;
        $("#dialog").classList.add("wide");
        $("#dialog").addEventListener("close", () => $("#dialog").classList.remove("wide"), { once: true });
        let pk = [];
        try { pk = await q(SP().from("v_prgg_penilaian").select("komponen_kode,penilai_nama,status").eq("kelompok_id", r.kelompok_id).eq("mk_id", mk.id)); }
        catch (_) { /* rincian penilai opsional */ }
        body.append(
          h("p", { class: "muted", text: `${mk.nama} · ${r.nim}${r.judul ? " · " + r.judul : ""}` }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Peran", "Bobot", "Nilai", "Kontribusi", "Penilai", "Status"].map((t) => h("th", { text: t })))),
            h("tbody", null, komp.map((k) => {
              const x = nilaiK(r, k), p = pk.find((y) => y.komponen_kode === k.kode) || {};
              return h("tr", null, h("td", { text: k.peran_penilai || k.nama }), h("td", { class: "num", text: Number(k.bobot) + "%" }),
                h("td", { class: "num", text: x.terisi ? f2(x.nilai) + (x.terisi < x.jumlah_butir ? "*" : "") : "—" }),
                h("td", { class: "num", text: x.terisi === x.jumlah_butir ? f2(x.kontribusi) : "—" }),
                h("td", { class: "small", text: p.penilai_nama || "—" }),
                h("td", null, p.status ? badgeStatus(p.status) : h("span", { class: "badge dim", text: "Belum ditugaskan" })));
            })),
            h("tfoot", null, h("tr", null, h("th", { colspan: 3, text: `Nilai akhir ${mk.nama}` }), h("th", { class: "num", text: f2(r.nilai_akhir) }),
              h("th", { colspan: 2 }, r.huruf ? h("span", { class: "badge ok", text: r.huruf }) : "—"))))),
          ...(r.status !== "aktif" ? [h("p", { class: "muted small", text: "Mahasiswa berstatus mundur — tidak mendapat nilai akhir." })] : []));
      }
      function csv() {
        const rows = saring();
        unduhCsv(`Rekap Nilai ${mk.nama} ${aktif.kode.replace("/", "-")} ${tglLokal()}.csv`,
          ["Mata Kuliah", "Kelompok", "Judul", "Pembimbing", "NIM", "Nama", "Status", ...komp.map((k) => `${k.peran_penilai || k.nama} (${Number(k.bobot)}%)`), "Nilai Akhir", "Huruf"],
          rows.map((r) => [mk.nama, r.kelompok_no, r.judul, r.pembimbing_nama, r.nim, r.nama, r.status,
            ...komp.map((k) => { const x = nilaiK(r, k); return x.terisi ? Number(x.nilai).toFixed(2) : ""; }), r.nilai_akhir ?? "", r.huruf ?? ""]));
      }
      const reset = () => { fr.page = 1; isiTabel(); };
      const kelOpsi = [...new Set(data.map((r) => r.kelompok_no))].sort((a, b) => a - b);
      const isiNilai = h("div", null,
        h("div", { class: "stats" },
          h("div", { class: "stat" }, h("b", { text: data.length }), h("span", { text: "Mahasiswa" })),
          h("div", { class: "stat" }, h("b", { text: data.filter((r) => r.nilai_akhir !== null).length }), h("span", { text: "Nilai akhir lengkap" })),
          h("div", { class: "stat warn" }, h("b", { text: data.filter((r) => r.nilai_akhir === null && r.status === "aktif").length }), h("span", { text: "Belum lengkap" })),
          Object.entries(huruf).sort().map(([k, n]) => h("div", { class: "stat" }, h("b", { text: n }), h("span", { text: "Huruf " + k })))),
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, judul, pembimbing…", value: fr.cari, on: { input: (e) => { fr.cari = e.target.value; reset(); } } }),
          h("select", { class: "input", "aria-label": "Kelompok", on: { change: (e) => { fr.kel = e.target.value; reset(); } } }, h("option", { value: "", text: "Semua kelompok" }),
            kelOpsi.map((k) => h("option", { value: String(k), text: "Kelompok " + k, selected: fr.kel === String(k) }))),
          h("select", { class: "input", "aria-label": "Kelengkapan", on: { change: (e) => { fr.lengkap = e.target.value; reset(); } } },
            [["", "Semua nilai"], ["ya", "Nilai lengkap"], ["tidak", "Belum lengkap"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.lengkap === k }))),
          h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { fr.urut = e.target.value; reset(); } } },
            [["kelompok", "Urut: Kelompok"], ["nama", "Urut: Nama A–Z"], ["nilai", "Urut: Nilai tertinggi"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.urut === k }))),
          info),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, h("th", { text: "#" }), h("th", { class: "num", text: "Kel" }), h("th", { text: "NIM" }), h("th", { text: "Nama" }), h("th", { text: "Pemb." }),
            komp.map((k) => h("th", { class: "num", title: k.peran_penilai || k.nama, text: `${singkat(k)} ${Number(k.bobot)}%` })),
            h("th", { class: "num", text: "Nilai Akhir" }), h("th", { text: "Huruf" }))),
          tbody)),
        pagerBox,
        h("p", { class: "muted small", style: { marginTop: "8px" }, text: `Nilai akhir ${mk.nama} = 50% Pembimbing + 25% Penguji 1 + 25% Penguji 2, muncul bila ketiganya lengkap. Angka abu-abu = penilaian belum final; huruf kuning = ada peran yang belum final.` }));
      const isiProgres = h("div");
      const isiCpmk = h("div");
      const panel = { nilai: isiNilai, progres: isiProgres, cpmk: isiCpmk };
      const dimuat = {};
      async function bukaTab(k) {
        fr.tab = k;
        $$(".tabs button").forEach((b) => { const on = b.dataset.k === k; b.classList.toggle("active", on); b.setAttribute("aria-selected", String(on)); });
        Object.entries(panel).forEach(([x, el]) => { el.hidden = x !== k; });
        if (dimuat[k] || k === "nilai") return;
        dimuat[k] = true;
        isiUlang(panel[k], h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
        try {
          if (k === "progres") isiUlang(isiProgres, await matriksProgres(aktif, kompAll, mks, false));
          if (k === "cpmk") isiUlang(isiCpmk, await panelCpmk(aktif, mk));
        } catch (e) { isiUlang(panel[k], h("div", { class: "notice bad", text: pesanError(e) })); }
      }
      const tabs = h("div", { class: "tabs", role: "tablist" },
        [["nilai", `Rekap nilai ${mk.nama}`], ["progres", "Progres penilaian"], ["cpmk", `Capaian CPMK ${mk.nama}`]].map(([k, l]) =>
          h("button", { type: "button", role: "tab", dataset: { k }, on: { click: () => bukaTab(k) } }, l)));
      tampil(
        kepala("PRGG · Rekapitulasi", `Rekap Nilai ${mk.nama}`, lvl === "pemantau" ? "Mode pemantau: hanya melihat. Klik baris untuk rincian." : "Klik baris untuk rincian per peran.",
          h("div", { class: "actions" }, pilihMk(mks, mk, () => viewRekap()), pilihPeriode(periode, aktif, viewRekap),
            h("button", { class: "btn btn-outline", type: "button", text: "Unduh CSV", on: { click: csv } }))),
        mks.length > 1 ? h("p", { class: "muted small", style: { marginTop: "-6px" }, text: "PRGG I dan PRGG II memakai kelompok yang sama, tetapi nilainya terpisah — pilih mata kuliah di kanan atas." }) : null,
        tabs, isiNilai, isiProgres, isiCpmk);
      isiTabel();
      bukaTab(fr.tab);
    }

    /* ================================================================ REKAP DOSEN (RPC prgg_rekap_saya)
       Dosen biasa: hanya kelompok yang ia bimbing/uji (per mata kuliah). Nilai penilai lain tampil
       setelah final (untuk saling membandingkan); nilai akhir setelah ketiga peran final. */
    const PERAN_URUT = ["pembimbing", "penguji1", "penguji2"];
    const URUT_SAYA = [["tgl_desc", "Tanggal responsi terbaru"], ["tgl_asc", "Tanggal responsi terlama"],
      ["nama", "Nama A–Z"], ["nilai", "Nilai akhir tertinggi"], ["kelompok", "Kelompok"]];
    const peranSayaLabel = (r) => String(r.peran_saya || "").split(",").filter(Boolean).map((x) => PERAN_SINGKAT[x] || x).join(", ");
    /** Sel nilai satu peran: angka (final / milik saya), atau status bila draf penilai lain. */
    function selPeran(r, kode) {
      const x = (r.komponen || {})[kode];
      if (!x) return h("td", { class: "num muted", text: "—" });
      const ket = `${PERAN_SINGKAT[kode]}: ${x.penilai || "belum ditugaskan"}${x.saya ? " (Anda)" : ""}`;
      if (x.nilai !== null && x.nilai !== undefined) {
        const draf = !x.final;
        return h("td", { class: "num" + (draf ? " kk-draf" : "") + (x.saya ? " prgg-saya" : ""),
          title: ket + (draf ? " · draf, belum dikirim" : x.terisi < x.jumlah_butir ? " · belum lengkap" : " · final"),
          text: f2(x.nilai) + (draf ? "*" : "") });
      }
      const t = x.status === "draf" ? "draf" : "—";
      return h("td", { class: "num muted small", title: ket + (x.status === "draf" ? " · sedang diisi (angka tampil setelah final)" : x.status === "belum" ? " · belum dinilai" : ""), text: t });
    }
    const nilaiCsv = (r, kode) => { const x = (r.komponen || {})[kode]; return x && x.nilai !== null && x.nilai !== undefined ? Number(x.nilai).toFixed(2) : ""; };

    async function viewRekapSaya() {
      memuat();
      const data = await q(SP().rpc("prgg_rekap_saya", { p_periode_id: null }));
      const fr = stK("rekapSaya", { periode: undefined, mk: "", cari: "", kel: "", lengkap: "", peran: "", urut: "tgl_desc", page: 1, size: 50 });
      // daftar periode (terbaru dulu) dari baris yang ada
      const periode = [];
      data.forEach((r) => { if (!periode.find((p) => p.id === r.periode_id)) periode.push({ id: r.periode_id, kode: r.periode_kode, nama: r.periode_nama }); });
      periode.sort((a, b) => String(b.kode).localeCompare(String(a.kode)));
      if (fr.periode === undefined || (fr.periode && !periode.some((p) => p.id === fr.periode))) fr.periode = periode[0] ? periode[0].id : "";
      const multiPeriode = () => !fr.periode && periode.length > 1;

      const tbody = h("tbody"), thead = h("thead"), pagerBox = h("div"), info = h("span", { class: "muted small" }), statsBox = h("div");
      const selKel = h("select", { class: "input", "aria-label": "Kelompok", on: { change: (e) => { fr.kel = e.target.value; reset(); } } });
      const selMk = h("select", { class: "input", "aria-label": "Mata kuliah", on: { change: (e) => { fr.mk = e.target.value; fr.kel = ""; isiOpsi(); reset(); } } });
      const dasar = () => data.filter((r) => (!fr.periode || r.periode_id === fr.periode) && (!fr.mk || r.mk_nama === fr.mk));
      function isiOpsi() {
        const perRows = data.filter((r) => !fr.periode || r.periode_id === fr.periode);
        const mks = [];
        perRows.forEach((r) => { if (!mks.find((m) => m.nama === r.mk_nama)) mks.push({ nama: r.mk_nama, urutan: r.mk_urutan }); });
        mks.sort((a, b) => a.urutan - b.urutan || a.nama.localeCompare(b.nama));
        if (fr.mk && !mks.some((m) => m.nama === fr.mk)) fr.mk = "";
        isiUlang(selMk, h("option", { value: "", text: "Semua mata kuliah" }), mks.map((m) => h("option", { value: m.nama, text: m.nama, selected: fr.mk === m.nama })));
        const kel = [];
        dasar().forEach((r) => { if (!kel.find((k) => k.id === r.kelompok_id)) kel.push({ id: r.kelompok_id, no: r.kelompok_no, per: r.periode_kode }); });
        kel.sort((a, b) => String(b.per).localeCompare(String(a.per)) || a.no - b.no);
        if (fr.kel && !kel.some((k) => k.id === fr.kel)) fr.kel = "";
        isiUlang(selKel, h("option", { value: "", text: "Semua kelompok" }),
          kel.map((k) => h("option", { value: k.id, text: (multiPeriode() ? k.per + " · " : "") + "Kelompok " + k.no, selected: fr.kel === k.id })));
      }
      function saring() {
        const c = fr.cari.trim().toLowerCase();
        const rows = dasar().filter((r) => (!c || [r.nama, r.nim, r.judul, r.pembimbing_nama, r.pembimbing_kode, r.mk_nama, r.periode_kode,
            "kelompok " + r.kelompok_no, r.tanggal, r.tanggal ? tgl(r.tanggal) : ""].some((x) => String(x || "").toLowerCase().includes(c)))
          && (!fr.kel || r.kelompok_id === fr.kel)
          && (!fr.lengkap || (fr.lengkap === "ya" ? r.nilai_akhir !== null : r.nilai_akhir === null))
          && (!fr.peran || String(r.peran_saya || "").split(",").some((p) => fr.peran === "pembimbing" ? p === "pembimbing" : p.startsWith("penguji"))));
        const nama = (a, b) => String(a.nama).localeCompare(String(b.nama), "id");
        const kel = (a, b) => String(b.periode_kode).localeCompare(String(a.periode_kode)) || a.kelompok_no - b.kelompok_no || a.mk_urutan - b.mk_urutan || nama(a, b);
        const tglCmp = (desc) => (a, b) => {
          if (!a.tanggal && !b.tanggal) return kel(a, b);
          if (!a.tanggal) return 1;
          if (!b.tanggal) return -1;
          return (desc ? b.tanggal.localeCompare(a.tanggal) : a.tanggal.localeCompare(b.tanggal)) || kel(a, b);
        };
        if (fr.urut === "tgl_desc") rows.sort(tglCmp(true));
        else if (fr.urut === "tgl_asc") rows.sort(tglCmp(false));
        else if (fr.urut === "nama") rows.sort((a, b) => nama(a, b) || a.mk_urutan - b.mk_urutan);
        else if (fr.urut === "nilai") rows.sort((a, b) => (b.nilai_akhir ?? -1) - (a.nilai_akhir ?? -1) || nama(a, b));
        else rows.sort(kel);
        return rows;
      }
      function isiStat() {
        const rows = dasar();
        const huruf = {};
        rows.forEach((r) => { if (r.huruf) huruf[r.huruf] = (huruf[r.huruf] || 0) + 1; });
        isiUlang(statsBox, h("div", { class: "stats" },
          h("div", { class: "stat" }, h("b", { text: new Set(rows.map((r) => r.mahasiswa_id)).size }), h("span", { text: "Mahasiswa" })),
          h("div", { class: "stat" }, h("b", { text: new Set(rows.map((r) => r.kelompok_id)).size }), h("span", { text: "Kelompok" })),
          h("div", { class: "stat" }, h("b", { text: rows.filter((r) => r.nilai_akhir !== null).length }), h("span", { text: "Nilai akhir lengkap" })),
          h("div", { class: "stat warn" }, h("b", { text: rows.filter((r) => r.nilai_akhir === null && r.status === "aktif").length }), h("span", { text: "Belum lengkap" })),
          Object.entries(huruf).sort().map(([k, n]) => h("div", { class: "stat" }, h("b", { text: n }), h("span", { text: "Huruf " + k })))));
      }
      function isiTabel() {
        const rows = saring(), mp = multiPeriode();
        const mkSatu = new Set(dasar().map((r) => r.mk_nama)).size <= 1;   // satu mata kuliah → kolom MK disembunyikan (nama MK ada di filter)
        const mkNama = mkSatu && dasar()[0] ? dasar()[0].mk_nama + " · " : "";
        info.textContent = `${mkNama}${rows.length} dari ${dasar().length} baris`;
        isiUlang(thead, h("tr", null, h("th", { text: "#" }), mp ? h("th", { text: "Periode" }) : null, mkSatu ? null : h("th", { text: "Mata Kuliah" }),
          h("th", { class: "num", text: "Kel" }), h("th", { text: "NIM" }), h("th", { text: "Nama" }), h("th", { text: "Peran saya" }),
          h("th", { class: "nowrap", text: "Tgl Responsi" }),
          PERAN_URUT.map((k) => h("th", { class: "num", text: PERAN_SINGKAT[k] })),
          h("th", { class: "num", text: "Nilai Akhir" }), h("th", { text: "Huruf" })));
        const awal = (fr.page - 1) * fr.size;
        isiUlang(tbody, ...(rows.length ? potong(rows, fr).map((r, i) => h("tr", { class: "click", tabindex: 0,
            on: { click: () => detailSaya(r), keydown: (e) => e.key === "Enter" && detailSaya(r) } },
          h("td", { class: "muted", text: awal + i + 1 }), mp ? h("td", { class: "nowrap small", text: r.periode_kode }) : null,
          mkSatu ? null : h("td", { class: "nowrap", text: r.mk_nama }), h("td", { class: "num", text: r.kelompok_no }), h("td", { class: "nowrap", text: r.nim }),
          h("td", { class: "kk-nama" }, h("div", { text: r.nama }), r.status !== "aktif" ? h("span", { class: "badge dim", text: "mundur" }) : null),
          h("td", { class: "small", text: peranSayaLabel(r) }),
          h("td", { class: "nowrap", text: r.tanggal ? tgl(r.tanggal) : "—" }),
          PERAN_URUT.map((k) => selPeran(r, k)),
          h("td", { class: "num", text: r.nilai_akhir === null ? "—" : f2(r.nilai_akhir) }),
          h("td", null, r.huruf ? h("span", { class: "badge ok", text: r.huruf })
            : h("span", { class: "badge dim", text: r.status !== "aktif" ? "Mundur" : "Belum lengkap" }))))
          : [h("tr", null, h("td", { colspan: 13, class: "muted", text: data.length ? "Tidak ada baris yang cocok dengan pencarian/filter." : "Belum ada kelompok PRGG yang Anda bimbing atau uji." }))]));
        isiUlang(pagerBox, pager(rows.length, fr, isiTabel, [25, 50, 100, 200]));
      }
      function detailSaya(r) {
        const anggota = data.filter((x) => x.kelompok_id === r.kelompok_id && x.mk_id === r.mk_id)
          .sort((a, b) => String(a.nama).localeCompare(String(b.nama), "id"));
        dialog({ title: `Kelompok ${r.kelompok_no} · ${r.mk_nama}`, body: null, ok: "Tutup" });
        const body = $("#dialog .dlg-body");
        $("#dialog .dlg-foot .btn-outline").hidden = true;
        $("#dialog").classList.add("wide");
        $("#dialog").addEventListener("close", () => $("#dialog").classList.remove("wide"), { once: true });
        const kom = r.komponen || {};
        const ada = PERAN_URUT.filter((k) => kom[k]);
        body.append(
          h("p", { class: "muted", text: `${r.periode_nama || r.periode_kode}${r.judul ? " · " + r.judul : ""}${r.tanggal ? " · responsi " + tgl(r.tanggal) : ""}` }),
          h("h4", { text: "Tim penilai" }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Peran", "Bobot", "Penilai", "Status", "Tanggal"].map((t, i) => h("th", { class: i === 1 ? "num" : "", text: t })))),
            h("tbody", null, ada.map((k) => {
              const x = kom[k];
              return h("tr", null, h("td", { text: PERAN_SINGKAT[k] + (x.saya ? " (Anda)" : "") }), h("td", { class: "num", text: x.bobot != null ? Number(x.bobot) + "%" : "—" }),
                h("td", { class: "small", text: x.penilai || "—" }),
                h("td", null, x.status ? badgeStatus(x.status) : h("span", { class: "badge dim", text: "Belum ditugaskan" })),
                h("td", { class: "nowrap", text: x.tanggal ? tgl(x.tanggal) : "—" }));
            })))),
          h("h4", { text: "Nilai anggota" }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, h("th", { text: "Nama" }), h("th", { text: "NIM" }), ada.map((k) => h("th", { class: "num", text: PERAN_SINGKAT[k] })),
              h("th", { class: "num", text: "Nilai Akhir" }), h("th", { text: "Huruf" }))),
            h("tbody", null, anggota.map((a) => h("tr", { class: a.mahasiswa_id === r.mahasiswa_id ? "prgg-pilih" : "" },
              h("td", null, a.nama, a.status !== "aktif" ? h("span", { class: "badge dim", style: { marginLeft: "6px" }, text: "mundur" }) : null),
              h("td", { class: "nowrap small", text: a.nim }), ada.map((k) => selPeran(a, k)),
              h("td", { class: "num", text: a.nilai_akhir === null ? "—" : f2(a.nilai_akhir) }),
              h("td", null, a.huruf ? h("span", { class: "badge ok", text: a.huruf }) : "—")))))),
          h("p", { class: "muted small", text: "Angka penilai lain tampil setelah mereka mengirim nilai final; \"draf\" = sedang diisi. Angka bertanda * = draf Anda sendiri. "
            + "Nilai akhir muncul setelah ketiga peran final. Nilai per butir/CPMK hanya terlihat oleh penilainya masing-masing." }));
      }
      function csv() {
        const rows = saring();
        const per = fr.periode ? (periode.find((p) => p.id === fr.periode) || {}).kode || "" : "semua periode";
        unduhCsv(`Rekap Nilai PRGG (kelompok saya) ${String(per).replace("/", "-")} ${tglLokal()}.csv`,
          ["Periode", "Mata Kuliah", "Kelompok", "Judul", "Pembimbing", "NIM", "Nama", "Status", "Peran Saya", "Tanggal Responsi",
            ...PERAN_URUT.map((k) => "Nilai " + PERAN_SINGKAT[k]), "Nilai Akhir", "Huruf"],
          rows.map((r) => [r.periode_kode, r.mk_nama, r.kelompok_no, r.judul, r.pembimbing_nama, r.nim, r.nama, r.status, peranSayaLabel(r), r.tanggal || "",
            ...PERAN_URUT.map((k) => nilaiCsv(r, k)), r.nilai_akhir ?? "", r.huruf ?? ""]));
        toast("CSV diunduh. Nilai penilai lain yang belum final dikosongkan.", "ok");
      }
      const reset = () => { fr.page = 1; isiTabel(); };
      const selPeriode = h("select", { class: "input", "aria-label": "Periode PRGG", style: { width: "auto", minWidth: "180px" },
        on: { change: (e) => { fr.periode = e.target.value; fr.kel = ""; isiOpsi(); isiStat(); reset(); } } },
        periode.length > 1 ? h("option", { value: "", text: "Semua periode", selected: !fr.periode }) : null,
        periode.map((p) => h("option", { value: p.id, text: p.nama || p.kode, selected: fr.periode === p.id })));
      selMk.addEventListener("change", () => isiStat());
      tampil(
        kepala("PRGG · Rekapitulasi", "Rekap Nilai PRGG — Kelompok Saya",
          "Hanya kelompok yang Anda bimbing atau uji. Nilai penilai lain tampil setelah mereka mengirim nilai final; nilai akhir muncul setelah ketiga penilai final. Klik baris untuk rincian kelompok.",
          h("div", { class: "actions" }, periode.length ? selPeriode : null,
            h("button", { class: "btn btn-outline", type: "button", text: "Unduh CSV", disabled: !data.length, on: { click: csv } }))),
        statsBox,
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", "aria-label": "Cari", placeholder: "Cari nama, NIM, judul, tanggal…", value: fr.cari,
            on: { input: (e) => { fr.cari = e.target.value; reset(); } } }),
          selMk, selKel,
          h("select", { class: "input", "aria-label": "Kelengkapan nilai", on: { change: (e) => { fr.lengkap = e.target.value; reset(); } } },
            [["", "Semua nilai"], ["ya", "Nilai lengkap"], ["tidak", "Belum lengkap"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.lengkap === k }))),
          h("select", { class: "input", "aria-label": "Peran saya", on: { change: (e) => { fr.peran = e.target.value; reset(); } } },
            [["", "Semua peran"], ["pembimbing", "Sebagai pembimbing"], ["penguji", "Sebagai penguji"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.peran === k }))),
          h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { fr.urut = e.target.value; reset(); } } },
            URUT_SAYA.map(([k, v]) => h("option", { value: k, text: "Urut: " + v, selected: fr.urut === k }))),
          info),
        h("div", { class: "table-wrap" }, h("table", { class: "data" }, thead, tbody)),
        pagerBox,
        h("p", { class: "muted small", style: { marginTop: "8px" },
          text: "Nilai akhir = 50% Pembimbing + 25% Penguji 1 + 25% Penguji 2 per mata kuliah. Angka abu-abu bertanda * = draf Anda (belum dikirim); \"draf\" = penilai lain sedang mengisi. Arahkan kursor ke angka untuk melihat nama penilai." }));
      isiOpsi(); isiStat(); isiTabel();
    }

    /** Capaian per CPMK (rerata berbobot peran) → ringkasan + unduhan untuk SIPORTO. */
    async function panelCpmk(periode, mk) {
      const [butir, pi] = await Promise.all([butirMk(mk.id), q(SP().rpc("prgg_capaian", { p_mk_id: mk.id }))]);
      const per = {}, byMhs = {};
      pi.forEach((x) => { (per[x.butir_no] ||= []).push(Number(x.skor)); (byMhs[x.mahasiswa_id] ||= { kel: x.kelompok_no, nim: x.nim, nama: x.nama, s: {} }).s[x.butir_no] = x.skor; });
      const rata = (a) => a.length ? a.reduce((s, v) => s + v, 0) / a.length : null;
      function unduh() {
        unduhCsv(`Capaian CPMK ${mk.nama} ${periode.kode.replace("/", "-")}.csv`,
          ["Mata Kuliah", "Kelompok", "NIM", "Nama", ...butir.map((b) => `CPMK-${b.no} (${b.pi || ""})`)],
          Object.values(byMhs).sort((a, b) => a.kel - b.kel || String(a.nama).localeCompare(String(b.nama), "id"))
            .map((m) => [mk.nama, m.kel, m.nim, m.nama, ...butir.map((b) => { const v = m.s[b.no]; return v == null ? "" : Number(v).toFixed(2); })]));
      }
      return h("div", null,
        h("p", { class: "muted", style: { marginBottom: "12px" }, text: `Skor CPMK ${mk.nama} per mahasiswa = rerata berbobot ketiga penilai (50/25/25) untuk butir tersebut; tabel menampilkan rerata seluruh mahasiswa aktif.` }),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["CPMK", "PI", "Capaian yang dinilai", "Rerata", "Terendah", "< 60", "Mahasiswa"].map((t, i) => h("th", { class: i >= 3 ? "num" : "", text: t })))),
          h("tbody", null, butir.map((b) => {
            const v = per[b.no] || [];
            return h("tr", null, h("td", { class: "nowrap", text: "CPMK-" + b.no }), h("td", { class: "small", text: b.pi || "—" }),
              h("td", null, h("div", { text: b.uraian })),
              h("td", { class: "num" }, h("b", { text: v.length ? f2(rata(v)) : "—" })), h("td", { class: "num", text: v.length ? f2(Math.min(...v)) : "—" }),
              h("td", { class: "num", text: v.filter((x) => x < 60).length }), h("td", { class: "num", text: v.length }));
          })))),
        h("div", { class: "actions", style: { marginTop: "12px" } },
          h("button", { class: "btn btn-outline", type: "button", text: "Unduh capaian per mahasiswa (CSV)", disabled: !pi.length, on: { click: unduh } })));
    }

    /** Matriks kelompok × (mata kuliah × peran). admin=true → kelompok & sel bisa diklik untuk mengelola. */
    async function matriksProgres(periode, komp, mks, admin, onUbah) {
      const [kel, pen, ang, tau] = await Promise.all([
        q(SP().from("prgg_kelompok").select("*").eq("periode_id", periode.id).order("no")),
        q(SP().from("v_prgg_penilaian").select("id,kelompok_id,komponen_id,komponen_kode,mk_id,mk_nama,peran_penilai,penilai_id,penilai_nama,penilai_kode,status,dikunci,tanggal,jumlah_terisi,jumlah_anggota,jumlah_butir,sumber,catatan").eq("periode_id", periode.id)),
        q(SP().from("v_prgg_anggota").select("kelompok_id,mahasiswa_id,nim,nama,status,urutan").eq("periode_id", periode.id).order("urutan")),
        q(SP().from("prgg_tautan").select("*").eq("periode_id", periode.id)),
      ]);
      const tautanBy = {};
      tau.forEach((t) => { (tautanBy[t.kelompok_id] ||= []).push(t); });
      const nTautan = (kid, mkId) => (tautanBy[kid] || []).filter((t) => mkId == null || t.mk_id === mkId)
        .reduce((s, t) => s + TAUTAN.filter(([kol]) => t[kol]).length, 0);
      const fs = stK("progres:" + periode.id + (admin ? ":a" : ""), { cari: "", saring: "", page: 1, size: 20 });
      const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
      const penBy = {};
      pen.forEach((p) => { penBy[p.kelompok_id + "|" + p.komponen_id] = p; });
      const angBy = {};
      ang.forEach((a) => { (angBy[a.kelompok_id] ||= []).push(a); });
      const n = (st) => pen.filter((p) => p.status === st).length;
      const belumTugas = kel.length * komp.length - pen.length;
      const multiMk = mks.length > 1;
      function sel(k, kp) {
        const p = penBy[k.id + "|" + kp.id];
        const isi = p ? [h("span", { class: "kk-kode", title: p.penilai_nama || "", text: p.penilai_kode || p.penilai_nama || "—" }), badgeStatus(p.status),
          p.jumlah_terisi && p.status !== "final" ? h("small", { class: "muted", text: `${p.jumlah_terisi}/${p.jumlah_anggota * p.jumlah_butir}` }) : null]
          : [h("span", { class: "badge dim", text: "Belum ditugaskan" })];
        const cls = "kk-sel" + (multiMk && kp.mk_urutan > 1 && kp.urutan === 1 ? " prgg-mk-awal" : "");
        if (!admin) return h("td", { class: cls }, isi);
        return h("td", { class: cls }, h("button", { type: "button", class: "kk-selbtn", title: `Kelola ${kp.mk_nama} ${kp.peran_penilai || kp.nama} kelompok ${k.no}`,
          on: { click: () => kelolaPenilaian(periode, k, kp, p, onUbah) } }, isi));
      }
      function isiTabel() {
        const c = fs.cari.toLowerCase();
        const rows = kel.filter((k) => {
          const a = angBy[k.id] || [];
          const pk = komp.map((kp) => penBy[k.id + "|" + kp.id]);
          return (!c || ["kelompok " + k.no, k.judul, ...a.map((x) => x.nama), ...a.map((x) => x.nim), ...pk.map((p) => p && p.penilai_nama), ...pk.map((p) => p && p.penilai_kode)]
            .some((x) => String(x || "").toLowerCase().includes(c)))
            && (!fs.saring || (fs.saring === "belum" ? pk.some((p) => !p || p.status !== "final") : fs.saring === "tugas" ? pk.some((p) => !p)
              : !nTautan(k.id)));
        });
        info.textContent = `${rows.length} dari ${kel.length} kelompok`;
        isiUlang(tbody, ...potong(rows, fs).map((k) => {
          const a = angBy[k.id] || [];
          const ringkasLink = multiMk ? mks.map((m) => `${m.nama} ${nTautan(k.id, m.id)}/6`).join(" · ")
            : (nTautan(k.id) ? `${nTautan(k.id)}/6 tautan` : "Tanpa tautan");
          return h("tr", null,
            h("td", { class: "prgg-kelcell" }, admin ? h("button", { type: "button", class: "kk-kel", on: { click: () => kelolaKelompok(periode, k, mks, tautanBy[k.id], pen.filter((p) => p.kelompok_id === k.id), onUbah) },
                title: "Ubah judul, tautan & anggota kelompok " + k.no }, h("b", { text: "Kel " + k.no }), h("span", { class: "prgg-ubah-ikon", "aria-hidden": "true", text: "✎" }))
              : h("b", { text: "Kel " + k.no }),
              h("div", { class: "prgg-judul small", title: k.judul || "", text: k.judul || "— judul belum diisi —" }),
              h("div", { class: "muted small", title: "Tautan dokumen terisi", text: ringkasLink })),
            h("td", { class: "small" }, h("details", null, h("summary", { text: `${a.filter((x) => x.status === "aktif").length} mahasiswa` }),
              h("ol", { class: "kk-anggota" }, a.map((x) => h("li", { class: x.status === "mundur" ? "mundur" : "" }, h("span", { text: x.nama }), h("small", { text: x.nim })))))),
            komp.map((kp) => sel(k, kp)));
        }));
        isiUlang(pagerBox, pager(rows.length, fs, isiTabel, [10, 20, 50]));
      }
      const thead = multiMk
        ? h("thead", null,
            h("tr", null, h("th", { rowspan: 2, text: "Kelompok & judul" }), h("th", { rowspan: 2, text: "Anggota" }),
              mks.map((m, i) => h("th", { colspan: komp.filter((k) => k.mk_id === m.id).length, class: "prgg-mk-head" + (i ? " prgg-mk-awal" : ""), text: m.nama }))),
            h("tr", null, komp.map((k) => h("th", { class: k.mk_urutan > 1 && k.urutan === 1 ? "prgg-mk-awal" : "", title: `${k.mk_nama} · ${k.peran_penilai || k.nama}`, text: `${singkat(k)} · ${Number(k.bobot)}%` }))))
        : h("thead", null, h("tr", null, h("th", { text: "Kelompok & judul" }), h("th", { text: "Anggota" }), komp.map((k) => h("th", { title: k.peran_penilai || k.nama, text: `${singkat(k)} · ${Number(k.bobot)}%` }))));
      const wrap = h("div", null,
        h("div", { class: "stats" },
          h("div", { class: "stat" }, h("b", { text: kel.length }), h("span", { text: "Kelompok" })),
          h("div", { class: "stat" }, h("b", { text: ang.filter((a) => a.status === "aktif").length }), h("span", { text: "Mahasiswa aktif" })),
          h("div", { class: "stat" }, h("b", { text: `${n("final")}/${kel.length * komp.length}` }), h("span", { text: "Penilaian final" })),
          h("div", { class: "stat warn" }, h("b", { text: n("draf") }), h("span", { text: "Draf" })),
          h("div", { class: "stat warn" }, h("b", { text: Math.max(0, belumTugas) }), h("span", { text: "Peran belum ditugaskan" }))),
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", placeholder: "Cari kelompok, judul, mahasiswa, dosen…", value: fs.cari, on: { input: (e) => { fs.cari = e.target.value; fs.page = 1; isiTabel(); } } }),
          h("select", { class: "input", "aria-label": "Saring kelompok", on: { change: (e) => { fs.saring = e.target.value; fs.page = 1; isiTabel(); } } },
            [["", "Semua kelompok"], ["belum", "Ada penilaian belum final"], ["tugas", "Ada peran belum ditugaskan"], ["link", "Belum ada tautan dokumen"]]
              .map(([k, v]) => h("option", { value: k, text: v, selected: fs.saring === k }))),
          info),
        admin && kel.length ? h("p", { class: "muted small", style: { margin: "0 0 8px" }, text: "Klik nomor kelompok (✎) untuk mengubah judul, tautan dokumen, dan anggota (tambah, pindah, keluarkan) tanpa unggah ulang CSV. Klik sel peran untuk mengganti penilai." }) : null,
        kel.length ? h("div", { class: "table-wrap" }, h("table", { class: "data kk-progres" }, thead, tbody))
          : h("div", { class: "empty", text: admin ? "Belum ada kelompok. Unggah daftar kelompok lewat tab “Upload kelompok (CSV)”." : "Belum ada kelompok pada periode ini." }),
        kel.length ? pagerBox : null);
      if (kel.length) isiTabel();
      return wrap;
    }

    /* ================================================================ ADMIN */
    async function viewAdmin() {
      const { isAdmin, lvl } = F();
      if (!isAdmin) return halamanError("Tidak diizinkan", "Halaman ini khusus admin PRGG.");
      memuat();
      const periode = await daftarPeriode(true);
      const aktif = periodeAktif(periode);
      const fa = stK("admin", { tab: "kelompok" });
      const muatUlang = () => viewAdmin();
      if (!aktif) {
        return tampil(kepala("PRGG · Admin", "Kelola PRGG", "Belum ada periode."),
          h("button", { class: "btn btn-primary", type: "button", text: "+ Periode baru", on: { click: () => periodeBaru(null) } }));
      }
      const [komp, mks] = await Promise.all([komponenPeriode(aktif.id), mkPeriode(aktif.id)]);
      const panel = { kelompok: h("div"), upload: h("div"), penilai: h("div"), komponen: h("div") };
      const label = { kelompok: "Kelompok & progres", upload: "Upload kelompok (CSV)", penilai: "Atur penilai", komponen: "Peran & rubrik" };
      // Pendaftaran PRGG lewat Hub Mahasiswa: DRAF, hanya superadmin (verifikator sementara)
      if (F().me && F().me.superadmin) { panel.daftar = h("div"); label.daftar = "Pendaftaran (draf)"; }
      if (!panel[fa.tab]) fa.tab = "kelompok";
      const dimuat = {};
      async function buka(k) {
        fa.tab = k;
        $$(".tabs button").forEach((b) => { const on = b.dataset.k === k; b.classList.toggle("active", on); b.setAttribute("aria-selected", String(on)); });
        Object.entries(panel).forEach(([x, el]) => { el.hidden = x !== k; });
        if (dimuat[k]) return;
        dimuat[k] = true;
        isiUlang(panel[k], h("div", { class: "loading-screen" }, h("span", { class: "spinner" })));
        try {
          if (k === "kelompok") isiUlang(panel[k], await matriksProgres(aktif, komp, mks, true, muatUlang));
          if (k === "upload") isiUlang(panel[k], panelUpload(aktif, () => { state.admin.tab = "penilai"; muatUlang(); }));
          if (k === "penilai") isiUlang(panel[k], await panelPenilai(aktif, komp, mks, muatUlang));
          if (k === "komponen") isiUlang(panel[k], await panelKomponen(aktif, komp, mks));
          if (k === "daftar") isiUlang(panel[k], await panelPendaftaran(aktif, muatUlang));
        } catch (e) { isiUlang(panel[k], h("div", { class: "notice bad", text: pesanError(e) })); }
      }
      const tabs = h("div", { class: "tabs", role: "tablist" }, Object.entries(label).map(([k, l]) =>
        h("button", { type: "button", role: "tab", dataset: { k }, on: { click: () => buka(k) } }, l)));
      const tutupSemua = komp.every((k) => !k.dibuka);
      const ringkasMk = mks.map((m) => {
        const km = komp.filter((k) => k.mk_id === m.id);
        const total = Number(km.reduce((a, k) => a + Number(k.bobot), 0).toFixed(3));
        const buka = km.filter((k) => k.dibuka).length;
        return h("div", { class: "prgg-mk-info" }, h("div", null, h("b", { text: m.nama }), m.semester_ke ? h("span", { class: "muted small", text: ` · semester ${m.semester_ke}` }) : null),
          h("div", { class: "small", text: km.map((k) => `${singkat(k)} ${Number(k.bobot)}%`).join(" · ") + (total !== 100 ? ` (total ${total}% — periksa!)` : "") }),
          h("span", { class: "badge " + (buka === km.length ? "ok" : buka ? "warn" : "dim"), text: buka === km.length ? "Semua peran dibuka" : buka ? `${buka}/${km.length} peran dibuka` : "Peran tertutup" }));
      });
      tampil(
        kepala("PRGG · Admin", "Kelola PRGG",
          lvl === "superadmin" ? "Anda membuka mode admin sebagai superadmin (akses penuh)." : "Kelompok, judul & tautan, pembimbing & penguji, unggah CSV — tanpa menyentuh spreadsheet.",
          h("div", { class: "actions" }, pilihPeriode(periode, aktif, viewAdmin),
            h("button", { class: "btn btn-outline", type: "button", text: "+ Periode baru", on: { click: () => periodeBaru(aktif) } }),
            aktif.dikunci ? h("button", { class: "btn btn-danger", type: "button", text: "Buka kunci periode", on: { click: () => kunciPeriode(aktif, false) } })
              : h("button", { class: "btn btn-outline", type: "button", text: "Kunci periode", on: { click: () => kunciPeriode(aktif, true) } }),
            aktif.dikunci ? null : h("button", { class: "btn btn-danger", type: "button", text: "Hapus periode", on: { click: () => hapusPeriode(aktif) } }))),
        h("div", { class: "card kk-periode" },
          h("dl", { class: "kv" },
            h("dt", { text: "Periode" }), h("dd", null, aktif.nama, " ", h("span", { class: "badge " + (aktif.dikunci ? "dim" : aktif.status === "berjalan" ? "ok" : ""), text: aktif.dikunci ? "Dikunci" : STATUS_PERIODE[aktif.status] })),
            h("dt", { text: "Tanggal" }), h("dd", { text: aktif.tanggal_mulai || aktif.tanggal_selesai ? `${tgl(aktif.tanggal_mulai)} – ${tgl(aktif.tanggal_selesai)}` : "—" }),
            h("dt", { text: "Mata kuliah" }), h("dd", null, h("div", { class: "prgg-mk-list" }, ringkasMk))),
          mks.length > 1 ? h("p", { class: "muted small", style: { margin: "10px 0 0" }, text: "Kelompok sama untuk PRGG I dan PRGG II (cukup sekali unggah). Penilai, nilai, dan huruf diatur terpisah per mata kuliah." }) : null,
          h("div", { class: "actions", style: { marginTop: "12px" } },
            h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Ubah keterangan periode", on: { click: () => ubahPeriode(aktif) } }))),
        aktif.dikunci ? h("div", { class: "notice info", text: "Periode dikunci: semua data dan nilai beku. Buka kunci (dengan alasan) bila perlu koreksi." }) : null,
        !aktif.dikunci && tutupSemua ? h("div", { class: "notice warn", text: "Semua peran masih tertutup: kartu penilaian belum tampil bagi dosen. Buka di tab “Peran & rubrik” (mis. PRGG I di semester 7, PRGG II di semester 8)." }) : null,
        aktif.catatan ? h("div", { class: "notice warn", style: { whiteSpace: "pre-wrap" }, text: aktif.catatan }) : null,
        tabs, Object.values(panel));
      buka(fa.tab);
    }

    async function periodeBaru(dari) {
      const fKode = h("input", { class: "input", placeholder: "2026/2027" });
      const fNama = h("input", { class: "input", placeholder: "PRGG 2026/2027" });
      const fStruktur = h("select", { class: "input" },
        [["prgg12", "PRGG I (semester 7) & PRGG II (semester 8) — kurikulum baru"], ["prgg", "Satu mata kuliah PRGG — kurikulum lama"]].map(([k, v]) => h("option", { value: k, text: v })));
      const fMulai = h("input", { class: "input", type: "date" }), fSelesai = h("input", { class: "input", type: "date" });
      fKode.addEventListener("input", () => { if (!fNama.dataset.ubah) fNama.value = fKode.value ? "PRGG " + fKode.value : ""; });
      fNama.addEventListener("input", () => { fNama.dataset.ubah = "1"; });
      const ok = await formDialog("Periode PRGG baru",
        `Satu periode = satu angkatan dengan satu daftar kelompok. Peran, bobot, dan rubrik CPMK disalin dari ${dari ? dari.nama : "periode terbaru"}; untuk PRGG I & II rubriknya sementara disamakan. Semua peran dimulai tertutup.`,
        [["Kode tahun ajaran", fKode], ["Nama periode", fNama], ["Mata kuliah", fStruktur, true], ["Tanggal mulai", fMulai], ["Tanggal selesai", fSelesai]], "Buat periode",
        () => /^\d{4}\/\d{4}( [A-Za-z0-9-]+)?$/.test(fKode.value.trim()) && fNama.value.trim() ? true : (toast("Isi kode (mis. 2026/2027) dan nama.", "bad"), false));
      if (!ok) return;
      try {
        const id = await q(SP().rpc("prgg_buat_periode", { p_kode: fKode.value.trim(), p_nama: fNama.value.trim(), p_salin_dari: dari ? dari.id : null,
          p_semester: null, p_tanggal_mulai: fMulai.value || null, p_tanggal_selesai: fSelesai.value || null, p_struktur: fStruktur.value }));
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
        await q(SP().from("prgg_periode").update({ nama: fNama.value.trim() || p.nama, status: fStatus.value,
          tanggal_mulai: fMulai.value || null, tanggal_selesai: fSelesai.value || null }).eq("id", p.id));
        toast("Periode diperbarui.", "ok"); viewAdmin();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function kunciPeriode(p, kunci) {
      if (kunci) {
        const pen = await q(SP().from("v_prgg_penilaian").select("status").eq("periode_id", p.id));
        const belum = pen.filter((x) => x.status !== "final").length;
        const ok = await dialog({ title: "Kunci periode?", ok: "Kunci periode",
          body: `${belum ? `Masih ada ${belum} penilaian yang belum final. ` : ""}Setelah dikunci, kelompok, penugasan, dan nilai ${p.nama} (semua mata kuliah) tidak dapat diubah.` });
        if (!ok) return;
      }
      const alasan = kunci ? null : await dialog({ title: "Buka kunci periode?", body: `Data ${p.nama} akan dapat diubah lagi.`, ok: "Buka kunci", danger: true,
        input: { label: "Alasan (wajib, tercatat)", required: true } });
      if (!kunci && !alasan) return;
      try { await q(SP().rpc("prgg_kunci_periode", { p_periode_id: p.id, p_kunci: kunci, p_alasan: alasan })); toast(kunci ? "Periode dikunci." : "Kunci periode dibuka.", "ok"); viewAdmin(); }
      catch (e) { toast(pesanError(e), "bad"); }
    }
    /** Hapus periode beserta seluruh mata kuliah, kelompok & nilainya (konfirmasi: ketik kode periode). */
    async function hapusPeriode(p) {
      let info = { kel: 0, ang: 0, isi: 0 };
      try {
        const [kel, ang, pen] = await Promise.all([
          q(SP().from("prgg_kelompok").select("id").eq("periode_id", p.id)),
          q(SP().from("prgg_anggota").select("mahasiswa_id").eq("periode_id", p.id)),
          q(SP().from("v_prgg_penilaian").select("status").eq("periode_id", p.id)),
        ]);
        info = { kel: kel.length, ang: ang.length, isi: pen.filter((x) => x.status !== "belum").length };
      } catch (_) { /* tetap tampilkan dialog */ }
      const fKode = h("input", { class: "input", placeholder: p.kode, autocomplete: "off", "aria-label": "Ketik kode periode" });
      const ok = await formDialog(`Hapus ${p.nama}?`,
        `Periode ini beserta mata kuliahnya (PRGG I/II), ${info.kel} kelompok, ${info.ang} anggota, dan ${info.isi} penilaian yang sudah berisi nilai akan dihapus permanen. ` +
        "Data mahasiswa tidak ikut terhapus. Tindakan ini tercatat di log audit dan tidak dapat dibatalkan.",
        [[`Ketik “${p.kode}” untuk mengonfirmasi`, fKode, true]], "Hapus periode",
        () => fKode.value.trim() === p.kode ? true : (toast(`Ketik kode periode “${p.kode}” persis.`, "bad"), false), false, true);
      if (!ok) return;
      try {
        const r = await q(SP().rpc("prgg_hapus_periode", { p_periode_id: p.id, p_konfirmasi: fKode.value.trim() }));
        try { sessionStorage.removeItem("sipintas.prgg.periode"); } catch (_) { /* abaikan */ }
        toast(`Periode ${r.periode} dihapus (${r.kelompok} kelompok, ${r.anggota} anggota, ${r.skor} skor).`, "ok");
        periodeCache = null; viewAdmin();
      } catch (e) { toast(pesanError(e), "bad"); }
    }

    /** Dialog berisi formulir. validasi() → true untuk menutup. */
    function formDialog(judul, teks, fields, ok = "Simpan", validasi = () => true, lebar = false, bahaya = false) {
      const dlg = $("#dialog");
      return new Promise((resolve) => {
        const btnOk = h("button", { class: "btn " + (bahaya ? "btn-danger" : "btn-primary"), type: "button", text: ok });
        const btnNo = h("button", { class: "btn btn-outline", type: "button", text: "Batal" });
        if (lebar) { dlg.classList.add("wide"); dlg.addEventListener("close", () => dlg.classList.remove("wide"), { once: true }); }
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

    /** Dialog satu sel matriks: ganti penilai (lewat prgg_atur_penilai), tanggal, buka kunci, isi nilai. */
    async function kelolaPenilaian(periode, kel, kp, p, onUbah) {
      const dosen = await api.dosenList();
      const terkunci = periode.dikunci || (p && p.dikunci);
      const fPenilai = h("select", { class: "input", disabled: terkunci },
        h("option", { value: "", text: "— belum ditentukan —" }),
        dosen.filter((d) => d.status !== "Nonaktif" || (p && d.orang_id === p.penilai_id))
          .map((d) => h("option", { value: d.orang_id, text: `${d.kode_dosen || "—"} · ${d.nama_gelar}`, selected: p && d.orang_id === p.penilai_id })));
      const fTgl = h("input", { class: "input", type: "date", value: (p && p.tanggal) || "", disabled: terkunci || !p });
      const dlg = $("#dialog");
      const tutup = () => dlg.close();
      async function simpan() {
        try {
          if ((fPenilai.value || "") !== ((p && p.penilai_id) || "")) {
            const res = await q(SP().rpc("prgg_atur_penilai", { p_periode_id: periode.id, p_data: [{ kelompok_id: kel.id, komponen_id: kp.id, penilai_id: fPenilai.value || null }] }));
            if (res.galat && res.galat.length) return toast(res.galat.map((g) => g.pesan).join(" "), "bad");
          }
          if (p && (fTgl.value || null) !== (p.tanggal || null) && fPenilai.value) {
            await q(SP().from("prgg_penilaian").update({ tanggal: fTgl.value || null }).eq("id", p.id));
          }
          tutup(); toast("Penugasan disimpan.", "ok"); onUbah && onUbah();
        } catch (e) { toast(/peran lain/.test(pesanError(e)) ? "Dosen ini sudah memegang peran lain di kelompok yang sama untuk mata kuliah ini." : pesanError(e), "bad"); }
      }
      async function bukaKunci() {
        tutup();
        const alasan = await dialog({ title: "Buka kunci nilai?", body: `${kp.mk_nama} ${kp.peran_penilai || kp.nama} Kelompok ${kel.no}`, ok: "Buka kunci", danger: true, input: { label: "Alasan (wajib, tercatat)", required: true } });
        if (!alasan) return;
        try { await q(SP().rpc("prgg_buka_kunci", { p_penilaian_id: p.id, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); onUbah && onUbah(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      const kunci = periode.dikunci;
      isiUlang(dlg,
        h("div", { class: "dlg-body" }, h("h2", { text: `${kp.mk_nama} · ${kp.peran_penilai || kp.nama} · Kelompok ${kel.no}` }),
          kel.judul ? h("p", { class: "muted small", text: kel.judul }) : null,
          p ? h("p", null, badgeStatus(p.status), " ", h("span", { class: "muted small", text: `${p.jumlah_terisi}/${p.jumlah_anggota * p.jumlah_butir} skor terisi` + (p.sumber !== "sipintas" ? ` · sumber: ${p.sumber}` : "") })) : null,
          h("div", { class: "form-grid" },
            h("div", { class: "field span-all" }, h("label", { text: kp.peran_penilai || "Penilai" }), fPenilai),
            h("div", { class: "field" }, h("label", { text: "Tanggal penilaian" }), fTgl)),
          h("p", { class: "muted small", text: "Satu dosen hanya boleh memegang satu peran dalam satu kelompok per mata kuliah. Untuk banyak kelompok sekaligus pakai tab “Atur penilai”." }),
          p && p.dikunci ? h("p", { class: "muted small", text: "Nilai sudah final; buka kunci dulu untuk mengganti penilai." }) : null,
          p && p.catatan ? h("div", { class: "note-box small", style: { whiteSpace: "pre-wrap" }, text: p.catatan }) : null),
        h("div", { class: "dlg-foot", style: { flexWrap: "wrap" } },
          h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: tutup } }),
          p && p.dikunci && !kunci ? h("button", { class: "btn btn-outline", type: "button", text: "Buka kunci", on: { click: bukaKunci } }) : null,
          p ? h("a", { class: "btn btn-outline", href: KR(`/nilai/${p.id}`), text: p.dikunci || kunci ? "Lihat nilai" : "Isi nilai (admin)", on: { click: tutup } }) : null,
          !terkunci ? h("button", { class: "btn btn-primary", type: "button", text: "Simpan", on: { click: simpan } }) : null));
      dlg.oncancel = null;
      dlg.showModal();
    }

    /** Dialog kelompok (admin): judul (PRGG I & II), tautan per mata kuliah, catatan, dan anggota (langsung tersimpan). */
    async function kelolaKelompok(periode, kel, mks, tautanKel, penKel, onUbah) {
      const dlg = $("#dialog");
      const off = periode.dikunci;
      let berubah = false;                       // anggota diubah → matriks dimuat ulang saat dialog ditutup
      const fJudul = h("textarea", { class: "input", rows: 2, value: kel.judul || "", disabled: off, maxlength: 500, "aria-label": "Judul topik PRGG" });
      const fCat = h("textarea", { class: "input", rows: 2, value: kel.catatan || "", disabled: off, "aria-label": "Catatan admin" });
      // tautan: satu set isian per mata kuliah
      const awalLink = {}, fLink = {};
      mks.forEach((m) => {
        const t = (tautanKel || []).find((x) => x.mk_id === m.id) || {};
        awalLink[m.id] = Object.fromEntries(TAUTAN.map(([kol]) => [kol, t[kol] || ""]));
        fLink[m.id] = Object.fromEntries(TAUTAN.map(([kol, l]) => [kol, h("input", { class: "input", type: "url", placeholder: "https://…",
          value: t[kol] || "", disabled: off, "aria-label": `Tautan ${l} ${m.nama}` })]));
      });
      let mkLink = mks[0];
      const linkBox = h("div");
      const hitungLink = (m) => `${m.nama} · ${TAUTAN.filter(([kol]) => fLink[m.id][kol].value.trim()).length}/6`;
      mks.forEach((m) => TAUTAN.forEach(([kol]) => fLink[m.id][kol].addEventListener("input", () => {
        const b = linkBox.querySelector(`button[data-mk="${m.id}"]`); if (b) b.textContent = hitungLink(m);
      })));
      function isiLink() {
        isiUlang(linkBox, mks.length > 1 ? h("div", { class: "prgg-mk", role: "group", "aria-label": "Tautan mata kuliah", style: { marginBottom: "10px" } },
          mks.map((m) => h("button", { type: "button", class: m.id === mkLink.id ? "active" : "", "aria-pressed": String(m.id === mkLink.id), dataset: { mk: m.id },
            on: { click: () => { mkLink = m; isiLink(); } } }, hitungLink(m)))) : null,
          h("div", { class: "form-grid" }, TAUTAN.map(([kol, l]) => h("div", { class: "field" }, h("label", { text: l }), fLink[mkLink.id][kol]))));
      }
      isiLink();
      const ubahTeks = () => fJudul.value.trim() !== (kel.judul || "") || fCat.value.trim() !== (kel.catatan || "")
        || mks.some((m) => TAUTAN.some(([kol]) => fLink[m.id][kol].value.trim() !== awalLink[m.id][kol]));

      async function simpan() {
        for (const m of mks) {
          const salah = TAUTAN.find(([kol]) => fLink[m.id][kol].value.trim() && !httpOk(fLink[m.id][kol].value));
          if (salah) { mkLink = m; isiLink(); return toast(`Tautan ${salah[1]} ${m.nama} harus diawali http:// atau https://`, "bad"); }
        }
        try {
          if (fJudul.value.trim() !== (kel.judul || "")) await q(SP().rpc("prgg_simpan_kelompok", { p_kelompok_id: kel.id, p_data: { judul: fJudul.value.trim() } }));
          for (const m of mks) {
            const data = {};
            TAUTAN.forEach(([kol]) => { const v = fLink[m.id][kol].value.trim(); if (v !== awalLink[m.id][kol]) data[kol] = v; });
            if (Object.keys(data).length) await q(SP().rpc("prgg_simpan_kelompok", { p_kelompok_id: kel.id, p_data: data, p_mk_id: m.id }));
          }
          if ((fCat.value.trim() || null) !== (kel.catatan || null)) await q(SP().from("prgg_kelompok").update({ catatan: fCat.value.trim() || null }).eq("id", kel.id));
          berubah = true; dlg.close(); toast("Kelompok diperbarui.", "ok");
        } catch (e) { toast(pesanError(e), "bad"); }
      }

      /* ---------- anggota: setiap aksi langsung tersimpan lewat RPC prgg_kelola_anggota ---------- */
      let anggota = [];
      const tbody = h("tbody"), pesanBox = h("div");
      async function muatAnggota() {
        anggota = await q(SP().from("v_prgg_anggota").select("mahasiswa_id,nim,nama,email,status,urutan,data_prgg,ada_nilai").eq("kelompok_id", kel.id).order("urutan"));
        isiAnggota();
      }
      async function aksi(nama, data, tombol) {
        if (tombol) tombol.disabled = true;
        try {
          const r = await q(SP().rpc("prgg_kelola_anggota", { p_kelompok_id: kel.id, p_aksi: nama, p_data: data }));
          berubah = true;
          toast(r.pesan, "ok");
          isiUlang(pesanBox, (r.peringatan || []).length ? h("div", { class: "notice warn", text: r.peringatan.map((w) => w.pesan).join(" ") }) : null);
          await muatAnggota();
          return true;
        } catch (e) { toast(pesanError(e), "bad"); if (tombol) tombol.disabled = false; return false; }
      }
      function barisEdit(a) {
        const fNama = h("input", { class: "input", value: a.nama || "", "aria-label": "Nama " + a.nim });
        const fEmail = h("input", { class: "input", type: "email", value: a.email || "", placeholder: "email (opsional)", "aria-label": "Email " + a.nim });
        const fKel = h("input", { class: "input", type: "number", min: "1", max: "999", placeholder: "No.", style: { width: "90px" }, "aria-label": "Pindah ke kelompok" });
        const simpanData = h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Simpan data", on: { click: (e) => {
          if (!fNama.value.trim()) return toast("Nama tidak boleh kosong.", "bad");
          aksi("ubah", { mahasiswa_id: a.mahasiswa_id, nama: fNama.value.trim(), email: fEmail.value.trim() }, e.currentTarget);
        } } });
        const pindah = h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Pindahkan", disabled: a.ada_nilai, on: { click: (e) => {
          if (!/^\d{1,3}$/.test(fKel.value.trim()) || +fKel.value === 0) return toast("Isi nomor kelompok tujuan.", "bad");
          aksi("pindah", { mahasiswa_id: a.mahasiswa_id, kelompok: fKel.value.trim() }, e.currentTarget);
        } } });
        return h("tr", { class: "prgg-edit" }, h("td", { colspan: 5 },
          h("div", { class: "prgg-edit-isi" },
            a.data_prgg ? h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Data mahasiswa" }),
              h("div", { class: "prgg-edit-baris" }, fNama, fEmail, simpanData))
              : h("p", { class: "muted small", text: "Nama & email berasal dari data induk MyDTGD (diubah oleh superadmin). Untuk NIM yang salah: keluarkan, lalu tambahkan NIM yang benar." }),
            h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Pindah ke kelompok lain" }),
              a.ada_nilai ? h("p", { class: "muted small", text: "Sudah punya nilai di kelompok ini — tidak bisa dipindah. Ubah status menjadi “mundur” bila perlu." })
                : h("div", { class: "prgg-edit-baris" }, fKel, pindah,
                  h("span", { class: "muted small", text: "Nomor yang belum ada akan dibuat sebagai kelompok baru." }))))));
      }
      let dibuka = null;
      function isiAnggota() {
        isiUlang(tbody, anggota.length ? anggota.flatMap((a, i) => {
          const sStatus = h("select", { class: "input", disabled: off, style: { height: "34px", width: "104px" }, "aria-label": "Status " + a.nama,
            on: { change: (e) => aksi("ubah", { mahasiswa_id: a.mahasiswa_id, status: e.target.value }, e.target) } },
            [["aktif", "Aktif"], ["mundur", "Mundur"]].map(([k, v]) => h("option", { value: k, text: v, selected: a.status === k })));
          let tahap = 0;
          const keluar = h("button", { class: "btn btn-sm btn-ghost prgg-keluar", type: "button", text: "Keluarkan", disabled: off || a.ada_nilai,
            title: a.ada_nilai ? "Sudah punya nilai — ubah status menjadi mundur" : "Keluarkan dari kelompok (data mahasiswa tetap ada)",
            on: { click: (e) => {
              if (!tahap) { tahap = 1; e.currentTarget.textContent = "Yakin keluarkan?"; e.currentTarget.classList.add("btn-danger");
                const b = e.currentTarget; setTimeout(() => { if (b.isConnected) { tahap = 0; b.textContent = "Keluarkan"; b.classList.remove("btn-danger"); } }, 4000); return; }
              aksi("keluarkan", { mahasiswa_id: a.mahasiswa_id }, e.currentTarget);
            } } });
          const ubah = h("button", { class: "btn btn-sm btn-ghost", type: "button", text: dibuka === a.mahasiswa_id ? "Tutup" : "Ubah", disabled: off,
            "aria-expanded": String(dibuka === a.mahasiswa_id), on: { click: () => { dibuka = dibuka === a.mahasiswa_id ? null : a.mahasiswa_id; isiAnggota(); } } });
          const baris = h("tr", { class: a.status === "mundur" ? "mundur" : "" },
            h("td", { class: "muted", text: i + 1 }), h("td", { class: "nowrap small", text: a.nim }),
            h("td", null, h("div", { text: a.nama }), a.email ? h("small", { class: "muted", text: a.email }) : null,
              a.ada_nilai ? h("span", { class: "badge dim kk-mini", text: "bernilai" }) : null),
            h("td", null, sStatus),
            h("td", { class: "nowrap" }, off ? null : [ubah, keluar]));
          return dibuka === a.mahasiswa_id && !off ? [baris, barisEdit(a)] : [baris];
        }) : [h("tr", null, h("td", { colspan: 5, class: "muted", text: "Belum ada anggota." }))]);
      }
      const tNim = h("input", { class: "input", placeholder: "22/498460/TK/54677", "aria-label": "NIM anggota baru" });
      const tNama = h("input", { class: "input", placeholder: "Nama (wajib bila NIM belum terdaftar)", "aria-label": "Nama anggota baru" });
      const tEmail = h("input", { class: "input", type: "email", placeholder: "Email (opsional)", "aria-label": "Email anggota baru" });
      const tBtn = h("button", { class: "btn btn-sm btn-primary", type: "button", text: "+ Tambah", on: { click: async (e) => {
        if (!tNim.value.trim()) return toast("Isi NIM mahasiswa.", "bad");
        if (await aksi("tambah", { nim: tNim.value.trim(), nama: tNama.value.trim(), email: tEmail.value.trim() }, e.currentTarget)) {
          tNim.value = tNama.value = tEmail.value = ""; tBtn.disabled = false; tNim.focus();
        }
      } } });
      [tNim, tNama, tEmail].forEach((el) => el.addEventListener("keydown", (e) => { if (e.key === "Enter") { e.preventDefault(); tBtn.click(); } }));

      async function hapus() {
        const adaNilai = (penKel || []).some((p) => p.jumlah_terisi > 0 || p.status !== "belum");
        berubah = false; dlg.close();
        const fKonf = h("input", { class: "input", placeholder: "HAPUS", autocomplete: "off", "aria-label": "Ketik HAPUS" });
        const ok = await formDialog(`Hapus Kelompok ${kel.no}?`,
          `Kelompok ${kel.no} (${anggota.length} anggota${kel.judul ? ", " + kel.judul : ""}) akan dihapus dari ${periode.nama} — untuk semua mata kuliah (PRGG I & II).` +
          (adaNilai ? " Kelompok ini SUDAH PUNYA NILAI — nilainya ikut terhapus permanen." : " Belum ada nilai yang tersimpan.") +
          " Data mahasiswa tetap ada; tindakan tercatat di log audit.",
          adaNilai ? [["Ketik “HAPUS” untuk mengonfirmasi", fKonf, true]] : [], "Hapus kelompok",
          () => !adaNilai || fKonf.value.trim() === "HAPUS" ? true : (toast("Ketik HAPUS (huruf kapital) untuk mengonfirmasi.", "bad"), false), false, true);
        if (!ok) { onUbah && onUbah(); return; }
        try {
          const r = await q(SP().rpc("prgg_hapus_kelompok", { p_kelompok_id: kel.id, p_konfirmasi: adaNilai ? fKonf.value.trim() : null }));
          toast(`Kelompok ${r.kelompok} dihapus (${r.anggota} anggota${r.skor ? ", " + r.skor + " skor" : ""}).`, "ok");
        } catch (e) { toast(pesanError(e), "bad"); }
        onUbah && onUbah();
      }
      let tutupPaksa = false;
      const btnTutup = h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => {
        if (!off && ubahTeks() && !tutupPaksa) {
          tutupPaksa = true; btnTutup.textContent = "Tutup tanpa menyimpan";
          return toast("Judul/tautan/catatan belum disimpan. Klik “Simpan”, atau klik sekali lagi untuk menutup tanpa menyimpan.");
        }
        dlg.close();
      } } });
      dlg.classList.add("wide");
      dlg.addEventListener("close", () => { dlg.classList.remove("wide"); if (berubah && onUbah) onUbah(); }, { once: true });
      isiUlang(dlg,
        h("div", { class: "dlg-body" }, h("h2", { text: `Kelompok ${kel.no}` }),
          h("p", { class: "muted small", text: `${periode.nama} · pembimbing & penguji diatur di tab “Atur penilai”.` }),
          h("div", { class: "form-grid" },
            h("div", { class: "field span-all" }, h("label", { text: mks.length > 1 ? "Judul topik (sama untuk PRGG I & PRGG II)" : "Judul topik PRGG" }), fJudul)),
          h("h3", { class: "prgg-sub", text: mks.length > 1 ? "Tautan dokumen (terpisah per mata kuliah)" : "Tautan dokumen" }),
          linkBox,
          h("div", { class: "form-grid", style: { marginTop: "12px" } }, h("div", { class: "field span-all" }, h("label", { text: "Catatan admin" }), fCat)),
          off ? null : h("div", { class: "actions end", style: { marginTop: "10px" } },
            h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Simpan judul, tautan & catatan", on: { click: simpan } })),
          h("h3", { class: "prgg-sub" }, "Anggota", mks.length > 1 ? h("span", { class: "muted small", text: " · berlaku untuk PRGG I & PRGG II" }) : null),
          h("p", { class: "muted small", style: { margin: "0 0 8px" }, text: off ? "Periode dikunci." :
            "Perubahan anggota langsung tersimpan (tanpa unggah ulang CSV). Mahasiswa “mundur” tidak dinilai; yang sudah bernilai tidak bisa dipindah/dikeluarkan." }),
          pesanBox,
          h("div", { class: "table-wrap" }, h("table", { class: "data prgg-anggota" },
            h("thead", null, h("tr", null, ["#", "NIM", "Nama", "Status", ""].map((t) => h("th", { text: t })))), tbody)),
          off ? null : h("div", { class: "prgg-tambah" }, h("b", { class: "small", text: "Tambah anggota" }),
            h("div", { class: "prgg-edit-baris" }, tNim, tNama, tEmail, tBtn),
            h("p", { class: "muted small", style: { margin: "4px 0 0" }, text: "Mahasiswa yang sudah terdaftar cukup NIM-nya. Bila ia anggota kelompok lain di periode ini (dan belum bernilai), ia dipindah ke kelompok ini." }))),
        h("div", { class: "dlg-foot" },
          off ? null : h("button", { class: "btn btn-danger", type: "button", style: { marginRight: "auto" }, text: "Hapus kelompok", on: { click: hapus } }),
          btnTutup));
      dlg.oncancel = (e) => { if (!off && ubahTeks() && !tutupPaksa) { e.preventDefault(); btnTutup.click(); } };
      dlg.showModal();
      try { await muatAnggota(); } catch (e) { isiUlang(tbody, h("tr", null, h("td", { colspan: 5, class: "muted", text: pesanError(e) }))); }
    }

    /* --------------------------------------------------------- CSV */
    /** Urai CSV: pemisah ; , atau tab dideteksi dari baris judul; mendukung tanda kutip & BOM. */
    function uraiCsv(teks) {
      teks = String(teks || "").replace(/^﻿/, "");
      const baris1 = teks.split(/\r?\n/).find((l) => l.trim()) || "";
      const hitungSep = (ch) => { let n = 0, kutip = false; for (const c of baris1) { if (c === '"') kutip = !kutip; else if (c === ch && !kutip) n++; } return n; };
      const kandidat = [[";", hitungSep(";")], [",", hitungSep(",")], ["\t", hitungSep("\t")]].sort((a, b) => b[1] - a[1]);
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
    const kunciKolom = (s) => String(s || "").toLowerCase().replace(/[\s_\-.()/:,]/g, "");
    const ALIAS_KEL = {
      kelompok: ["kelompok", "kel", "nokelompok", "kelompokno", "group"], nim: ["nim", "nomorinduk"],
      nama: ["nama", "namamahasiswa", "mahasiswa"], email: ["email", "surel", "emailugm", "emailmahasiswa"],
      judul: ["judul", "judultopik", "judultopikprgg", "topik", "judulprgg"],
    };
    /** Peta judul kolom → kunci. Bila beberapa judul cocok, alias yang lebih awal di daftar yang dipakai. */
    function petaKolom(judul, alias) {
      const kandidat = {}, abaikan = [];
      judul.forEach((j, i) => {
        const kk = kunciKolom(j);
        let cocok = false;
        Object.entries(alias).forEach(([kunci, al]) => {
          const pos = al.map(kunciKolom).indexOf(kk);
          if (pos >= 0) { cocok = true; if (!kandidat[kunci] || pos < kandidat[kunci][1]) kandidat[kunci] = [i, pos]; }
        });
        if (!cocok && j.trim()) abaikan.push(j.trim());
      });
      const peta = Object.fromEntries(Object.entries(kandidat).map(([k, [i]]) => [k, i]));
      return { peta, abaikan };
    }
    function bacaFile(input) {
      return new Promise((resolve, reject) => {
        const f = input.files && input.files[0];
        if (!f) return resolve("");
        if (/\.xlsx?$/i.test(f.name)) return reject(new Error("File Excel belum didukung. Di Excel/Google Sheets pilih Unduh/Save As → CSV."));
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
        (res.peringatan || []).length ? h("div", { class: "card" }, h("h2", { text: `Catatan (${res.peringatan.length})` }),
          h("ul", { class: "kk-list" }, res.peringatan.slice(0, 300).map((g) => h("li", { text: (g.baris ? `Baris ${g.baris}: ` : "") + g.pesan })))) : null);
    }
    /** Membungkus <input type=file> menjadi zona pilih file yang rapi (sama dengan modul KK/KP). */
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
        nama.textContent = f ? `${f.name} · ${f.size < 1048576 ? Math.max(1, Math.round(f.size / 1024)) + " KB" : (f.size / 1048576).toFixed(1) + " MB"}` : "";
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

    function panelUpload(periode, onSimpan) {
      if (periode.dikunci) return h("div", { class: "notice info", text: "Periode dikunci; daftar kelompok tidak dapat diubah." });
      const fFile = h("input", { class: "input", type: "file", accept: ".csv,.txt,text/csv", "aria-label": "File CSV" });
      const fTeks = h("textarea", { class: "input", rows: 6, "aria-label": "Isi CSV",
        placeholder: "kelompok;nim;nama;email;judul\n1;22/498460/TK/54677;Nama Mahasiswa Satu;;Judul topik kelompok 1\n1;22/493360/TK/54040;Nama Mahasiswa Dua;;" });
      const fGanti = h("input", { type: "checkbox" });
      const hasil = h("div");
      let payload = null;
      const btnPeriksa = h("button", { class: "btn btn-outline", type: "button", text: "Periksa", on: { click: () => periksa(false) } });
      const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan ke database", disabled: true, on: { click: () => periksa(true) } });
      [fFile, fGanti].forEach((f) => f.addEventListener("change", () => { payload = null; btnSimpan.disabled = true; }));
      fTeks.addEventListener("input", () => { payload = null; btnSimpan.disabled = true; if (fTeks.value && fFile.value) kosongkanFile(fFile); });
      fFile.addEventListener("change", () => { if (fFile.files.length) fTeks.value = ""; });
      function siapkan(teks) {
        const { sep, rows } = uraiCsv(teks);
        if (rows.length < 2) throw new Error("File harus berisi baris judul dan minimal satu baris data.");
        // sheet lama: judul 3 baris → cari baris judul yang memuat "nim"
        const iJudul = rows.findIndex((r) => r.some((c) => kunciKolom(c) === "nim"));
        if (iJudul < 0) throw new Error("Kolom wajib “nim” tidak ditemukan di baris judul.");
        const { peta, abaikan } = petaKolom(rows[iJudul], ALIAS_KEL);
        if (!("kelompok" in peta)) throw new Error("Kolom wajib “kelompok” tidak ditemukan di baris judul.");
        const data = rows.slice(iJudul + 1).map((r, i) => {
          const o = { baris: iJudul + i + 2 };
          Object.entries(peta).forEach(([k, idx]) => { o[k] = String(r[idx] ?? "").trim(); });
          return o;
        }).filter((o) => o.nim || o.kelompok);
        return { data, sep, abaikan, kolom: Object.keys(peta) };
      }
      async function periksa(simpan) {
        try {
          btnPeriksa.disabled = btnSimpan.disabled = true;
          if (!simpan || !payload) {
            const teks = fFile.files && fFile.files[0] ? await bacaFile(fFile) : fTeks.value;
            if (!teks.trim()) throw new Error("Pilih file CSV atau tempel isinya terlebih dahulu.");
            payload = siapkan(teks);
          }
          if (simpan) {
            const ok = await dialog({ title: "Simpan daftar kelompok?", ok: "Simpan",
              body: fGanti.checked ? "Mode GANTI: mahasiswa yang tidak ada di file akan dikeluarkan (atau ditandai mundur bila sudah punya nilai)."
                : "Kelompok, anggota, dan judul di file akan ditambahkan/diperbarui — berlaku untuk PRGG I dan PRGG II. Setelah itu atur pembimbing & penguji di tab “Atur penilai”." });
            if (!ok) { btnPeriksa.disabled = false; btnSimpan.disabled = false; return; }
          }
          const res = await q(SP().rpc("prgg_impor_kelompok", { p_periode_id: periode.id, p_baris: payload.data, p_simpan: simpan, p_ganti: fGanti.checked }));
          isiUlang(hasil,
            h("p", { class: "muted small", text: `Terbaca ${payload.data.length} baris · pemisah “${payload.sep === "\t" ? "tab" : payload.sep}” · kolom: ${payload.kolom.join(", ")}` +
              (payload.abaikan.length ? ` · diabaikan: ${payload.abaikan.join(", ")}` : "") }),
            laporanImpor(res, [["baris", "Baris"], ["kelompok", "Kelompok"], ["kelompok_baru", "Kelompok baru"], ["mahasiswa_baru", "Mahasiswa baru"],
              ["anggota_baru", "Anggota baru"], ["judul", "Judul terisi"], ["pindah", "Pindah kelompok"], ["dikeluarkan", "Dikeluarkan"], ["mundur", "Ditandai mundur"]]));
          btnSimpan.disabled = !res.ok || res.disimpan;
          btnPeriksa.disabled = false;
          if (res.disimpan) { toast("Daftar kelompok tersimpan.", "ok"); payload = null; kosongkanFile(fFile); onSimpan && setTimeout(onSimpan, 1200); }
        } catch (e) { toast(pesanError(e), "bad"); btnPeriksa.disabled = false; }
      }
      return h("div", null,
        h("div", { class: "card" }, h("h2", { text: "1. Siapkan file" }),
          h("p", null, "Satu baris per mahasiswa dengan lima kolom: ", h("code", { text: "kelompok, nim, nama, email, judul" }), "."),
          h("ul", { class: "kk-list", style: { maxHeight: "none", margin: "8px 0" } },
            h("li", { text: "Pemisah boleh koma (,), titik koma (;), atau tab (salin langsung dari Excel/Google Sheets)." }),
            h("li", { text: "Wajib: kelompok dan nim. Nama wajib bila NIM belum terdaftar; email dan judul opsional (judul cukup di salah satu baris kelompok)." }),
            h("li", { text: "Cukup sekali unggah per angkatan: kelompok yang sama dipakai untuk PRGG I dan PRGG II." }),
            h("li", { text: "NIM yang mirip NIM terdaftar (kemungkinan salah ketik) ditolak sebelum disimpan." }),
            h("li", { text: "Setelah tersimpan: pembimbing & penguji diatur di tab “Atur penilai”. Tautan dokumen (proposal, laporan, poster, produk — terpisah untuk PRGG I dan PRGG II) diisi langsung di sistem oleh admin (klik kelompok di tab “Kelompok & progres”) atau oleh dosen pembimbing (tombol “Ubah judul & tautan” di formulir)." }),
            h("li", { text: "Perubahan kecil (tambah, pindah, keluarkan satu mahasiswa, atau ubah judul) tidak perlu unggah ulang: buka tab “Kelompok & progres” lalu klik nomor kelompoknya." })),
          h("div", { class: "actions", style: { marginTop: "10px" } },
            h("a", { class: "btn btn-outline btn-sm", href: "assets/template/prgg_kelompok.csv", download: "template_kelompok_prgg.csv", text: "Unduh template CSV" }),
            h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Unduh daftar saat ini (CSV)", on: { click: () => eksporKelompok(periode) } }))),
        h("div", { class: "card" }, h("h2", { text: "2. Unggah & periksa" }),
          h("div", { class: "form-grid" },
            h("div", { class: "field span-all" }, zonaFile(fFile, { judul: "Pilih file CSV atau seret ke sini", hint: "CSV / TXT · maks. 2 MB" })),
            h("div", { class: "field span-all" }, h("label", { text: "…atau tempel isi CSV / salin dari Excel" }), fTeks),
            h("label", { class: "kk-check span-all" }, fGanti, " Ganti seluruh daftar (mahasiswa yang tidak ada di file dikeluarkan)")),
          h("div", { class: "actions end", style: { marginTop: "12px" } }, btnPeriksa, btnSimpan),
          hasil));
    }
    async function eksporKelompok(periode) {
      try {
        const [ang, kel] = await Promise.all([
          q(SP().from("v_prgg_anggota").select("kelompok_id,kelompok_no,nim,nama,email,status,urutan").eq("periode_id", periode.id).order("kelompok_no").order("urutan")),
          q(SP().from("prgg_kelompok").select("id,judul").eq("periode_id", periode.id)),
        ]);
        const jb = Object.fromEntries(kel.map((k) => [k.id, k.judul || ""]));
        const sudah = new Set();
        unduhCsv(`Kelompok PRGG ${periode.kode.replace("/", "-")}.csv`, ["kelompok", "nim", "nama", "email", "judul"],
          ang.filter((a) => a.status === "aktif").map((a) => {
            const pertama = !sudah.has(a.kelompok_id); sudah.add(a.kelompok_id);
            return [a.kelompok_no, a.nim, a.nama, a.email || "", pertama ? jb[a.kelompok_id] : ""];
          }));
      } catch (e) { toast(pesanError(e), "bad"); }
    }

    /* ================================================================ ATUR PENILAI (interaktif, PRGG I & II) */
    async function panelPenilai(periode, komp, mks, onUbah) {
      const [kel, ang, pen, dosen] = await Promise.all([
        q(SP().from("prgg_kelompok").select("id,no,judul").eq("periode_id", periode.id).order("no")),
        q(SP().from("prgg_anggota").select("kelompok_id,status").eq("periode_id", periode.id)),
        q(SP().from("v_prgg_penilaian").select("kelompok_id,komponen_id,penilai_id,status,dikunci").eq("periode_id", periode.id)),
        api.dosenList(),
      ]);
      if (!kel.length) return h("div", { class: "empty", text: "Belum ada kelompok. Unggah daftar kelompok lewat tab “Upload kelompok (CSV)”." });
      const aktifDosen = dosen.filter((d) => d.status !== "Nonaktif");
      const namaDosen = Object.fromEntries(dosen.map((d) => [d.orang_id, d]));
      const awal = {}, kunci = {}, sel = {}, cek = {};
      pen.forEach((p) => { awal[p.kelompok_id + "|" + p.komponen_id] = p.penilai_id || ""; kunci[p.kelompok_id + "|" + p.komponen_id] = p.dikunci; });
      const nAng = {};
      ang.filter((a) => a.status === "aktif").forEach((a) => { nAng[a.kelompok_id] = (nAng[a.kelompok_id] || 0) + 1; });
      const beku = periode.dikunci;
      const multiMk = mks.length > 1;
      const opsi = (pilih, kosong = "—") => [h("option", { value: "", text: kosong }),
        ...aktifDosen.concat(pilih && !aktifDosen.find((d) => d.orang_id === pilih) && namaDosen[pilih] ? [namaDosen[pilih]] : [])
          .map((d) => h("option", { value: d.orang_id, text: `${d.kode_dosen || "—"} · ${d.nama}`, selected: d.orang_id === pilih }))];
      const infoUbah = h("span", { class: "muted small" });
      const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan perubahan", disabled: true, on: { click: simpan } });
      const btnBatal = h("button", { class: "btn btn-outline", type: "button", text: "Batalkan", disabled: true, on: { click: () => { dirty = false; onUbah && onUbah(); } } });
      const bebanBox = h("div"), galatBox = h("div");
      function perubahan() {
        const out = [];
        kel.forEach((k) => komp.forEach((kp) => {
          const key = k.id + "|" + kp.id, el = sel[key];
          if (el && el.value !== (awal[key] || "")) out.push({ kelompok_id: k.id, komponen_id: kp.id, penilai_id: el.value || null });
        }));
        return out;
      }
      /** Peran ganda dalam satu kelompok & mata kuliah (diperiksa di layar sebelum dikirim). */
      function bentrok() {
        const out = [];
        kel.forEach((k) => mks.forEach((m) => {
          const dipakai = {};
          komp.filter((kp) => kp.mk_id === m.id).forEach((kp) => {
            const v = sel[k.id + "|" + kp.id].value;
            if (!v) return;
            if (dipakai[v]) out.push({ k, m, kp, d: namaDosen[v] });
            dipakai[v] = true;
          });
        }));
        return out;
      }
      function segar() {
        const ub = perubahan();
        const bt = bentrok();
        Object.entries(sel).forEach(([key, el]) => el.classList.toggle("kk-ubah", el.value !== (awal[key] || "")));
        Object.values(sel).forEach((el) => el.classList.remove("invalid"));
        bt.forEach((b) => komp.filter((kp) => kp.mk_id === b.m.id).forEach((kp) => {
          const el = sel[b.k.id + "|" + kp.id]; if (el.value && namaDosen[el.value] === b.d) el.classList.add("invalid");
        }));
        isiUlang(galatBox, bt.length ? h("div", { class: "notice bad", text: `Dosen yang sama memegang dua peran di kelompok yang sama: ` +
          bt.slice(0, 5).map((b) => `Kel ${b.k.no} ${b.m.nama} (${(b.d && b.d.kode_dosen) || "?"})`).join(", ") + (bt.length > 5 ? ", …" : "") + ". Perbaiki sel bertanda merah." }) : null);
        infoUbah.textContent = ub.length ? `${ub.length} perubahan belum disimpan` : "Tidak ada perubahan";
        btnSimpan.disabled = !ub.length || bt.length > 0;
        btnBatal.disabled = !ub.length;
        dirty = ub.length > 0;
        const beban = {};
        Object.entries(sel).forEach(([key, el]) => {
          if (!el.value) return;
          const kp = komp.find((x) => String(x.id) === key.split("|")[1]);
          const kol = (multiMk ? kp.mk_nama + " " : "") + singkat(kp);
          (beban[el.value] ||= {})[kol] = ((beban[el.value] || {})[kol] || 0) + 1;
        });
        const kolom = komp.map((kp) => (multiMk ? kp.mk_nama + " " : "") + singkat(kp));
        const baris = Object.entries(beban).map(([id, b]) => ({ d: namaDosen[id] || { nama: "?" }, b, total: Object.values(b).reduce((a, c) => a + c, 0) }))
          .sort((a, b) => b.total - a.total || String(a.d.nama).localeCompare(String(b.d.nama), "id"));
        const kosong = kel.length * komp.length - Object.values(sel).filter((el) => el.value).length;
        isiUlang(bebanBox, h("details", { class: "card kk-beban" },
          h("summary", null, h("b", { text: "Beban dosen" }), h("span", { class: "muted small", text: ` · ${baris.length} dosen · ${kosong} sel belum ada penilai` })),
          h("div", { class: "table-wrap", style: { marginTop: "10px" } }, h("table", { class: "data" },
            h("thead", null, h("tr", null, h("th", { text: "Dosen" }), kolom.map((k) => h("th", { class: "num", text: k })), h("th", { class: "num", text: "Total" }))),
            h("tbody", null, baris.map((x) => h("tr", null, h("td", null, h("b", { text: x.d.kode_dosen || "" }), " ", x.d.nama),
              kolom.map((k) => h("td", { class: "num", text: x.b[k] || "" })), h("td", { class: "num", text: x.total }))))))));
      }
      // isi massal
      const mKomp = h("select", { class: "input", "aria-label": "Peran" }, komp.map((k) => h("option", { value: k.id, text: (multiMk ? k.mk_nama + " · " : "") + (k.peran_penilai || k.nama) })));
      const mDosen = h("select", { class: "input", "aria-label": "Dosen" }, opsi("", "— kosongkan —"));
      function pasang(el, nilai) {
        if (nilai && !Array.from(el.options).some((o) => o.value === nilai)) el.append(...opsi(nilai).slice(1).filter((o) => o.value === nilai));
        el.value = nilai;
      }
      function terapkanMassal() {
        const dipilih = kel.filter((k) => cek[k.id].checked);
        if (!dipilih.length) return toast("Centang dulu kelompok yang akan diisi.");
        let lewat = 0;
        dipilih.forEach((k) => {
          const el = sel[k.id + "|" + mKomp.value];
          if (el.disabled) { lewat++; return; }
          pasang(el, mDosen.value);
        });
        segar();
        toast(`${dipilih.length - lewat} kelompok diisi${lewat ? `, ${lewat} dilewati (nilai sudah final)` : ""}. Klik “Simpan perubahan”.`);
      }
      /** Salin penilai PRGG I → PRGG II (peran sama) untuk kelompok tercentang, atau semua bila tidak ada yang dicentang. */
      function salinMk() {
        const [m1, m2] = mks;
        const dipilih = kel.filter((k) => cek[k.id].checked);
        const target = dipilih.length ? dipilih : kel;
        let n = 0, lewat = 0;
        target.forEach((k) => komp.filter((kp) => kp.mk_id === m1.id).forEach((kp1) => {
          const kp2 = komp.find((x) => x.mk_id === m2.id && x.kode === kp1.kode);
          if (!kp2) return;
          const src = sel[k.id + "|" + kp1.id].value, el = sel[k.id + "|" + kp2.id];
          if (!src || el.value === src) return;
          if (el.disabled) { lewat++; return; }
          pasang(el, src); n++;
        }));
        segar();
        toast(`${n} sel ${m2.nama} disalin dari ${m1.nama}${dipilih.length ? "" : " (semua kelompok)"}${lewat ? `, ${lewat} dilewati (nilai sudah final)` : ""}. Klik “Simpan perubahan”.`);
      }
      const cekSemua = h("input", { type: "checkbox", "aria-label": "Pilih semua kelompok", on: { change: (e) => kel.forEach((k) => { cek[k.id].checked = e.target.checked; }) } });
      const tbody = h("tbody", null, kel.map((k) => {
        cek[k.id] = h("input", { type: "checkbox", "aria-label": `Pilih kelompok ${k.no}` });
        return h("tr", null,
          h("td", null, cek[k.id]),
          h("td", { class: "prgg-kelcell" }, h("b", { text: "Kel " + k.no }), h("div", { class: "muted small", text: `${nAng[k.id] || 0} mhs` }),
            k.judul ? h("div", { class: "prgg-judul small", title: k.judul, text: k.judul }) : null),
          komp.map((kp) => {
            const key = k.id + "|" + kp.id;
            const el = h("select", { class: "input kk-pilih", disabled: beku || !!kunci[key], title: kunci[key] ? "Nilai sudah final — buka kunci dulu untuk mengganti penilai" : "",
              "aria-label": `${kp.mk_nama} ${kp.peran_penilai || kp.nama} kelompok ${k.no}`, on: { change: segar } }, opsi(awal[key] || ""));
            sel[key] = el;
            return h("td", { class: multiMk && kp.mk_urutan > 1 && kp.urutan === 1 ? "prgg-mk-awal" : "" }, el, kunci[key] ? h("span", { class: "badge ok kk-mini", text: "final" }) : null);
          }));
      }));
      async function simpan() {
        const ub = perubahan();
        if (!ub.length || bentrok().length) return;
        try {
          btnSimpan.disabled = true;
          const res = await q(SP().rpc("prgg_atur_penilai", { p_periode_id: periode.id, p_data: ub }));
          dirty = false;
          if (res.galat && res.galat.length) toast(res.galat.map((g) => g.pesan).join(" "), "bad");
          toast(`${res.diubah} penugasan disimpan.`, "ok");
          onUbah && onUbah();
        } catch (e) {
          toast(/peran lain/.test(pesanError(e)) ? "Dosen yang sama memegang dua peran di satu kelompok (mata kuliah sama). Tidak ada yang disimpan." : pesanError(e), "bad");
          btnSimpan.disabled = false;
        }
      }
      const thead = multiMk
        ? h("thead", null,
            h("tr", null, h("th", { rowspan: 2 }, cekSemua), h("th", { rowspan: 2, text: "Kelompok" }),
              mks.map((m, i) => h("th", { colspan: komp.filter((k) => k.mk_id === m.id).length, class: "prgg-mk-head" + (i ? " prgg-mk-awal" : ""), text: m.nama + (m.semester_ke ? ` · semester ${m.semester_ke}` : "") }))),
            h("tr", null, komp.map((k) => h("th", { class: k.mk_urutan > 1 && k.urutan === 1 ? "prgg-mk-awal" : "", text: singkat(k) }))))
        : h("thead", null, h("tr", null, h("th", null, cekSemua), h("th", { text: "Kelompok" }), komp.map((k) => h("th", { text: `${singkat(k)} · ${k.peran_penilai || ""}` }))));
      const wrap = h("div", null,
        beku ? h("div", { class: "notice info", text: "Periode dikunci; penugasan tidak dapat diubah." }) : null,
        h("p", { class: "muted", style: { marginBottom: "10px" },
          text: "Pilih dosen pembimbing dan penguji tiap kelompok" + (multiMk ? " untuk PRGG I dan PRGG II" : "") + ", atau centang beberapa kelompok lalu pakai “Isi massal”. Satu dosen hanya satu peran per kelompok per mata kuliah. Perubahan tersimpan setelah klik “Simpan perubahan”." }),
        beku ? null : h("div", { class: "toolbar kk-massal" }, h("b", { text: "Isi massal:" }), mKomp, mDosen,
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Terapkan ke kelompok tercentang", on: { click: terapkanMassal } }),
          multiMk ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: `Salin ${mks[0].nama} → ${mks[1].nama}`,
            title: "Isi penilai PRGG II sama dengan PRGG I (kelompok tercentang, atau semua bila tidak ada yang dicentang)", on: { click: salinMk } }) : null),
        galatBox,
        h("div", { class: "table-wrap" }, h("table", { class: "data kk-penilai" }, thead, tbody)),
        bebanBox,
        beku ? null : h("div", { class: "scorebar" }, infoUbah, h("div", { class: "actions" }, btnBatal, btnSimpan)));
      segar();
      return wrap;
    }

    async function panelKomponen(periode, komp, mks) {
      const butirSemua = await Promise.all(mks.map((m) => butirMk(m.id)));
      async function atur(k, buka, el) {
        try { await q(SP().rpc("prgg_atur_komponen", { p_komponen_id: k.id, p_dibuka: buka })); k.dibuka = buka; toast(`${k.mk_nama} ${k.peran_penilai || k.nama} ${buka ? "dibuka" : "ditutup"}.`, "ok"); }
        catch (e) { el.checked = !buka; toast(pesanError(e), "bad"); }
      }
      return h("div", null,
        h("p", { class: "muted", style: { marginBottom: "12px" }, text: "Peran yang dibuka tampil sebagai kartu di dashboard dosen — mis. buka PRGG I di semester 7 dan PRGG II di semester 8. Bobot dan rubrik CPMK hanya dapat diubah superadmin." }),
        mks.map((m, i) => h("section", { class: "prgg-mk-sec" },
          h("h2", null, m.nama, m.semester_ke ? h("span", { class: "muted small", text: ` · semester ${m.semester_ke}` }) : null),
          h("div", { class: "grid grid-3", style: { marginBottom: "12px" } }, komp.filter((k) => k.mk_id === m.id).map((k) => {
            const sw = h("input", { type: "checkbox", checked: k.dibuka, disabled: periode.dikunci, "aria-label": `Buka ${m.nama} ${k.peran_penilai || k.nama}`,
              on: { change: (e) => atur(k, e.target.checked, e.target) } });
            return h("div", { class: "card" },
              h("div", { class: "split" },
                h("div", null, h("h3", { style: { margin: "0 0 2px" }, text: k.peran_penilai || k.nama }),
                  h("span", { class: "muted small", text: `${Number(k.bobot)}% nilai ${m.nama} · ${k.jumlah_butir} CPMK` })),
                h("label", { class: "kk-switch" }, sw, h("span", { text: "Kartu dibuka" }))));
          })),
          h("details", { class: "card" }, h("summary", null, h("b", { text: `Rubrik ${m.nama} (${butirSemua[i].length} CPMK)` })),
            h("div", { class: "table-wrap", style: { marginTop: "10px" } }, h("table", { class: "data" }, h("thead", null, h("tr", null, ["No", "PI", "CPMK", "Indikator", "Rubrik"].map((t) => h("th", { text: t })))),
              h("tbody", null, butirSemua[i].map((b) => h("tr", null, h("td", { text: b.no }), h("td", { class: "nowrap", text: b.pi || "—" }),
                h("td", { class: "small", text: b.clo || "—" }), h("td", { text: b.uraian }),
                h("td", { class: "small" }, Array.isArray(b.rubrik) ? h("details", { class: "kk-rubrik" }, h("summary", { text: "4 tingkat" }),
                  h("ul", null, b.rubrik.map((t, j) => h("li", null, h("b", { text: LEVEL[j] || "" }), h("span", { text: t }))))) : "—"))))))))));
    }

    /* ================================================================ PENDAFTARAN PRGG (Hub Mahasiswa) — DRAF
       Tahap I (usulan mandiri) & Tahap II (tema dosen + bidding perorangan). Tab admin hanya untuk superadmin selama draf;
       halaman "Tema PRGG" untuk semua dosen. Server: migrasi 20261208002000_prgg_hub_pendaftaran.sql. */
    const ST_DAFTAR = { draf: ["Draf", "dim"], diajukan: ["Menunggu keputusan", "warn"], revisi: ["Revisi", "bad"], disetujui: ["Disetujui", "ok"], ditolak: ["Ditolak", "bad"] };
    const ST_BID = { menunggu: ["Menunggu", "warn"], diterima: ["Ditempatkan", "ok"], tidak: ["Tidak ditempatkan", "dim"] };
    const bdg = (map, s) => { const [t, c] = map[s] || [s, "dim"]; return h("span", { class: "badge " + c, text: t }); };
    const nmDosen = (d) => (d ? `${d.kode ? d.kode + " · " : ""}${d.nama}` : "—");
    const DRAF_DAFTAR = () => h("div", { class: "notice info" }, h("span", null, h("b", { text: "Draf / uji coba. " }),
      "Pendaftaran PRGG lewat Hub Mahasiswa (sipintas/hub.html#/prgg) belum diresmikan — berlaku tahun depan. Jalur Google Form + unggah CSV kelompok tetap berjalan."));

    /** Dialog tambah/ubah tema. admin=true: boleh memilih dosen pengusul. */
    async function temaDialog(t, P, admin) {
      const dosen = admin ? await api.dosenList() : [];
      const fDosen = admin ? h("select", { class: "input", "aria-label": "Dosen pengusul" }, h("option", { value: "", text: "— pilih dosen —" }),
        dosen.filter((d) => d.status !== "Nonaktif" || (t && t.dosen && d.orang_id === t.dosen.id))
          .map((d) => h("option", { value: d.orang_id, text: `${d.kode_dosen || "—"} · ${d.nama_gelar || d.nama}`, selected: t && t.dosen && d.orang_id === t.dosen.id }))) : null;
      const fJudul = h("textarea", { class: "input", rows: 2, maxlength: 300, value: (t && t.judul) || "", "aria-label": "Judul tema" });
      const fDesk = h("textarea", { class: "input", rows: 5, maxlength: 3000, value: (t && t.deskripsi) || "", placeholder: "Batasan / ruang lingkup, lokasi, data & metode, keluaran yang diharapkan…", "aria-label": "Batasan tema" });
      const fKbk = h("input", { class: "input", maxlength: 100, value: (t && t.kbk) || "", placeholder: "mis. Hidrografi, Kadaster, Fotogrametri", "aria-label": "KBK" });
      const fKuota = h("input", { class: "input", type: "number", min: "1", max: String(P.anggota_maks), value: (t && t.kuota) || P.anggota_maks, "aria-label": "Kuota mahasiswa" });
      const fAktif = h("input", { type: "checkbox", checked: !t || t.aktif !== false });
      const ok = await formDialog(t ? "Ubah tema PRGG" : "Tema PRGG baru",
        `1 tema = 1 kelompok. Kuota = jumlah mahasiswa (maks. ${P.anggota_maks}). Mahasiswa memilih tema di Hub Mahasiswa saat Tahap II dibuka.`,
        [...(admin ? [["Dosen pengusul (calon pembimbing)", fDosen, true]] : []), ["Judul tema", fJudul, true], ["Batasan / uraian", fDesk, true],
          ["KBK (opsional)", fKbk], ["Kuota mahasiswa", fKuota], ["Tampil untuk mahasiswa", h("label", { class: "kk-check" }, fAktif, " Aktif")]], "Simpan",
        () => {
          if (admin && !fDosen.value) { toast("Pilih dosen pengusul.", "bad"); return false; }
          if (fJudul.value.trim().length < 3) { toast("Judul tema wajib diisi.", "bad"); return false; }
          const k = Number(fKuota.value);
          if (!(k >= 1 && k <= P.anggota_maks)) { toast(`Kuota 1–${P.anggota_maks} mahasiswa.`, "bad"); return false; }
          return true;
        }, true);
      if (!ok) return false;
      const data = { judul: fJudul.value.trim(), deskripsi: fDesk.value.trim(), kbk: fKbk.value.trim(), kuota: Number(fKuota.value), aktif: fAktif.checked };
      if (t) data.id = t.id; else data.periode_id = P.id;
      if (admin) data.dosen_id = fDosen.value;
      try { await q(SP().rpc("prgg_tema_simpan", { p_data: data })); toast(t ? "Tema diperbarui." : "Tema ditambahkan.", "ok"); return true; }
      catch (e) { toast(pesanError(e), "bad"); return false; }
    }

    /* ---------- dosen: Tema PRGG saya */
    async function viewTema() {
      const { isDosen } = F();
      if (!isDosen) return halamanError("Tidak diizinkan", "Halaman tema hanya untuk dosen.");
      memuat();
      const r = await q(SP().rpc("prgg_tema_saya"));
      const P = r.periode;
      const tambah = P && P.tema_buka ? h("button", { class: "btn btn-primary", type: "button", text: "+ Tema baru",
        on: { click: async () => { if (await temaDialog(null, P, false)) viewTema(); } } }) : null;
      const head = kepala("PRGG · Tema", "Tema PRGG saya",
        "Pasang tema/batasan PRGG untuk Tahap II. Mahasiswa memilih tema (bidding perorangan); admin/Kaprodi menempatkan mahasiswa sesuai kuota menjadi satu kelompok — Anda menjadi calon pembimbingnya.",
        h("div", { class: "actions" }, tambah));
      if (!P) return tampil(head, DRAF_DAFTAR(), h("div", { class: "empty", text: "Belum ada periode pendaftaran PRGG yang dibuka admin." }));
      const kartu = r.tema.map((t) => {
        const terisi = !!t.kelompok;
        const bisa = P.tema_buka && !terisi;
        return h("div", { class: "card" },
          h("div", { class: "kph-aksi" }, h("h3", { style: { margin: 0 }, text: t.judul }), h("span", { class: "spacer" }),
            t.kbk ? h("span", { class: "badge dim", text: t.kbk }) : null,
            terisi ? h("span", { class: "badge ok", text: `Kelompok ${t.kelompok.kelompok_no ?? ""} ditetapkan` }) : t.aktif ? h("span", { class: "badge", text: "Aktif" }) : h("span", { class: "badge dim", text: "Nonaktif" })),
          t.deskripsi ? h("p", { class: "muted small", style: { whiteSpace: "pre-wrap", margin: "6px 0 0" }, text: t.deskripsi }) : null,
          h("p", { class: "small", style: { margin: "8px 0" }, text: `Kuota ${t.kuota} mahasiswa · ${t.peminat.length} peminat` }),
          t.peminat.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Prioritas", "Nama", "NIM", "Alasan", "Status"].map((x) => h("th", { text: x })))),
            h("tbody", null, t.peminat.map((p) => h("tr", null, h("td", { class: "num", text: p.prioritas }), h("td", { text: p.nama }),
              h("td", { class: "nowrap small", text: p.nim || "—" }), h("td", { class: "small", text: p.alasan || "—" }), h("td", null, bdg(ST_BID, p.status)))))))
            : h("p", { class: "muted small", text: "Belum ada mahasiswa yang memilih tema ini." }),
          bisa ? h("div", { class: "actions end", style: { marginTop: "10px" } },
            !t.peminat.length ? h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Hapus", on: { click: async (e) => {
              if (!(await dialog({ title: "Hapus tema?", body: t.judul, ok: "Hapus", danger: true }))) return;
              try { await q(SP().rpc("prgg_tema_hapus", { p_id: t.id })); toast("Tema dihapus.", "ok"); viewTema(); } catch (err) { toast(pesanError(err), "bad"); }
            } } }) : null,
            h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Ubah", on: { click: async () => { if (await temaDialog(t, P, false)) viewTema(); } } })) : null);
      });
      tampil(head, DRAF_DAFTAR(),
        h("div", { class: "notice " + (P.tema_buka ? "ok" : "warn"), text: `${P.nama}: ` + (P.tema_buka ? "pemasangan tema dibuka — tambah atau ubah tema Anda." :
          "pemasangan tema sedang ditutup admin (hanya dapat dilihat).") + (P.tahap2_buka ? " Bidding mahasiswa (Tahap II) sedang berjalan." : "") }),
        kartu.length ? kartu : h("div", { class: "empty", text: P.tema_buka ? "Belum ada tema. Klik “+ Tema baru”." : "Anda belum memasang tema pada periode ini." }));
    }

    /* ---------- admin: tab Pendaftaran (draf, superadmin) */
    async function panelPendaftaran(periode, onUbah) {
      const [data, beban] = await Promise.all([
        q(SP().rpc("prgg_daftar_admin_data", { p_periode: periode.id })),
        q(SP().rpc("prgg_daftar_beban", { p_periode: periode.id })),
      ]);
      const P = data.periode;
      const fp = stK("daftar:" + periode.id, { sub: "usulan", saring: "keputusan" });
      const bebanBy = Object.fromEntries(beban.map((b) => [b.orang_id, b]));
      const labelBeban = (id) => { const b = bebanBy[id]; return b ? ` — ${b.kelompok_bimbingan} kelompok, ${b.usulan_menunggu} usulan, ${b.tema_aktif} tema` : ""; };

      // pengaturan tahap
      const sw = (k, label) => { const el = h("input", { type: "checkbox", checked: !!P[k], "aria-label": label }); return [el, h("label", { class: "kk-switch" }, el, h("span", { text: label }))]; };
      const [f1, l1] = sw("tahap1_buka", "Tahap I dibuka (usulan mandiri)");
      const [fT, lT] = sw("tema_buka", "Dosen boleh memasang tema");
      const [f2, l2] = sw("tahap2_buka", "Tahap II dibuka (bidding tema dosen)");
      const fB1 = h("input", { class: "input", type: "date", value: P.batas_tahap1 || "", "aria-label": "Batas Tahap I" });
      const fB2 = h("input", { class: "input", type: "date", value: P.batas_tahap2 || "", "aria-label": "Batas Tahap II" });
      const fMin = h("input", { class: "input", type: "number", min: "1", max: "10", value: P.anggota_min, "aria-label": "Anggota minimal" });
      const fMaks = h("input", { class: "input", type: "number", min: "1", max: "10", value: P.anggota_maks, "aria-label": "Anggota maksimal" });
      const fBid = h("input", { class: "input", type: "number", min: "1", max: "5", value: P.bid_maks, "aria-label": "Maks. pilihan tema" });
      const fCat = h("textarea", { class: "input", rows: 2, maxlength: 1000, value: P.catatan || "", placeholder: "Pengumuman untuk mahasiswa (tampil di Hub Mahasiswa)", "aria-label": "Catatan untuk mahasiswa" });
      const btnAtur = h("button", { class: "btn btn-primary", type: "button", text: P.diatur ? "Simpan pengaturan" : "Buka pendaftaran periode ini", on: { click: async () => {
        btnAtur.disabled = true;
        try {
          await q(SP().rpc("prgg_daftar_atur_simpan", { p_periode: periode.id, p_data: { tahap1_buka: f1.checked, tema_buka: fT.checked, tahap2_buka: f2.checked,
            batas_tahap1: fB1.value, batas_tahap2: fB2.value, anggota_min: fMin.value, anggota_maks: fMaks.value, bid_maks: fBid.value, catatan: fCat.value } }));
          toast("Pengaturan pendaftaran tersimpan.", "ok"); onUbah && onUbah();
        } catch (e) { toast(pesanError(e), "bad"); btnAtur.disabled = false; }
      } } });
      const atur = h("div", { class: "card" }, h("h2", { text: "Pengaturan pendaftaran" }),
        !P.diatur ? h("p", { class: "notice warn", text: "Periode ini belum dipakai untuk pendaftaran. Atur lalu simpan untuk membukanya di Hub Mahasiswa." }) : null,
        h("div", { class: "hb-adm-atur" }, l1, lT, l2,
          h("div", { class: "field" }, h("label", { text: "Batas Tahap I" }), fB1), h("div", { class: "field" }, h("label", { text: "Batas Tahap II" }), fB2),
          h("div", { class: "field" }, h("label", { text: "Anggota min." }), fMin), h("div", { class: "field" }, h("label", { text: "Anggota maks." }), fMaks),
          h("div", { class: "field" }, h("label", { text: "Maks. pilihan tema" }), fBid)),
        h("div", { class: "field", style: { marginTop: "10px" } }, h("label", { text: "Catatan untuk mahasiswa" }), fCat),
        h("div", { class: "actions end", style: { marginTop: "10px" } }, btnAtur),
        h("p", { class: "muted small", style: { marginTop: "8px" }, text: "Mahasiswa uji coba diberi akses aplikasi “prggdaftar” (Pendaftaran PRGG) di Pengguna & Akses. Halaman mahasiswa: Hub Mahasiswa → tab PRGG. Dosen memasang tema di SIPINTAS → PRGG → Tema PRGG." }));

      const nMenunggu = data.daftar.filter((d) => d.status === "diajukan").length;
      const subs = [["usulan", `Usulan Tahap I${nMenunggu ? ` (${nMenunggu})` : ""}`], ["tema", `Tema & bidding Tahap II (${data.tema.length})`], ["beban", "Beban dosen"]];
      const isi = h("div");
      const seg = h("div", { class: "seg-tabs hb-seg", role: "tablist" }, subs.map(([k, l]) => h("button", { type: "button", role: "tab", class: fp.sub === k ? "active" : "",
        "aria-selected": String(fp.sub === k), dataset: { k }, on: { click: () => { fp.sub = k; seg.querySelectorAll("button").forEach((b) => { const on = b.dataset.k === k; b.classList.toggle("active", on); b.setAttribute("aria-selected", String(on)); }); bukaSub(); } } }, l)));
      function bukaSub() {
        if (fp.sub === "usulan") isiUlang(isi, panelUsulan());
        else if (fp.sub === "tema") isiUlang(isi, panelTemaAdmin());
        else isiUlang(isi, panelBeban());
      }

      /* usulan Tahap I + hasil tema */
      function panelUsulan() {
        const SARING = [["keputusan", "Perlu keputusan"], ["proses", "Draf & revisi"], ["disetujui", "Disetujui"], ["ditolak", "Ditolak"], ["semua", "Semua"]];
        const cocok = (d) => fp.saring === "semua" || (fp.saring === "keputusan" ? d.status === "diajukan" : fp.saring === "proses" ? ["draf", "revisi"].includes(d.status) : d.status === fp.saring);
        const rows = data.daftar.filter(cocok);
        const tb = h("tbody", null, rows.map((d) => h("tr", { class: "kph-baris" },
          h("td", null, bdg(ST_DAFTAR, d.status), d.sumber === "tema" ? h("span", { class: "kph-sub", text: "dari tema dosen" }) : null),
          h("td", null, h("b", { text: d.ketua.nama }), h("span", { class: "kph-sub", text: d.ketua.nim || "" }),
            h("span", { class: "kph-sub", text: `${d.anggota.filter((x) => ["diterima", "minta_keluar"].includes(x.status)).length} anggota` +
              (d.anggota.some((x) => x.status === "diundang") ? " · ada undangan menunggu" : "") })),
          h("td", { class: "small" }, h("div", { text: d.judul || "—" })),
          h("td", { class: "small" }, h("div", { text: nmDosen(d.calon_pembimbing) }),
            d.status === "disetujui" && d.pembimbing && d.pembimbing[0] && d.calon_pembimbing && d.pembimbing[0].id !== d.calon_pembimbing.id
              ? h("span", { class: "kph-sub", text: "→ " + nmDosen(d.pembimbing[0]) }) : null),
          h("td", { class: "num", text: d.kelompok_no ?? "—" }),
          h("td", null, h("button", { class: "btn btn-sm " + (d.status === "diajukan" ? "btn-primary" : "btn-outline"), type: "button",
            text: d.status === "diajukan" ? "Periksa" : "Lihat", on: { click: () => periksa(d) } })))));
        const csv = () => {
          const ok = data.daftar.filter((d) => d.status === "disetujui" && d.kelompok_no).sort((a, b) => a.kelompok_no - b.kelompok_no);
          const baris = [];
          ok.forEach((d) => d.anggota.filter((x) => ["diterima", "minta_keluar"].includes(x.status)).forEach((x, i) =>
            baris.push([d.kelompok_no, x.nim || "", x.nama, x.email || "", i === 0 ? (d.kelompok_judul || d.judul || "") : ""])));
          if (!baris.length) return toast("Belum ada kelompok yang disetujui/ditetapkan.");
          unduhCsv(`Pendaftaran PRGG ${periode.kode.replace("/", "-")}.csv`, ["kelompok", "nim", "nama", "email", "judul"], baris);
        };
        return h("div", null,
          h("div", { class: "toolbar" },
            h("select", { class: "input", "aria-label": "Saring status", on: { change: (e) => { fp.saring = e.target.value; isiUlang(isi, panelUsulan()); } } },
              SARING.map(([k, l]) => h("option", { value: k, text: l, selected: fp.saring === k }))),
            h("span", { class: "muted small", text: `${rows.length} dari ${data.daftar.length} pengajuan` }), h("span", { class: "grow" }),
            h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Unduh CSV kelompok (format unggah)", on: { click: csv } })),
          rows.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Status", "Ketua & anggota", "Tema", "Calon → pembimbing", "Kel.", ""].map((x) => h("th", { text: x })))), tb))
            : h("div", { class: "empty", text: "Tidak ada pengajuan pada saringan ini." }));
      }

      async function periksa(d) {
        const dosen = await api.dosenList();
        const dlg = $("#dialog");
        const diputus = d.status !== "diajukan";
        const pemb0 = (d.pembimbing && d.pembimbing[0] && d.pembimbing[0].id) || (d.calon_pembimbing && d.calon_pembimbing.id) || "";
        const fPemb = h("select", { class: "input", disabled: diputus, "aria-label": "Dosen pembimbing" }, h("option", { value: "", text: "— pilih dosen pembimbing —" }),
          dosen.filter((x) => x.status !== "Nonaktif").map((x) => h("option", { value: x.orang_id, selected: x.orang_id === pemb0,
            text: `${x.kode_dosen || "—"} · ${x.nama_gelar || x.nama}${labelBeban(x.orang_id)}${d.calon_pembimbing && x.orang_id === d.calon_pembimbing.id ? " (calon)" : ""}` })));
        const fCat = h("textarea", { class: "input", rows: 2, maxlength: 1000, disabled: diputus && d.status !== "draf", "aria-label": "Catatan untuk mahasiswa",
          placeholder: "Wajib untuk revisi/tolak; opsional untuk setujui" });
        const tutup = () => dlg.close();
        async function putus(aksi, tombol) {
          if (aksi !== "setujui" && !fCat.value.trim()) return toast("Catatan/alasan wajib diisi.", "bad");
          if (aksi === "setujui" && !fPemb.value) return toast("Pilih dosen pembimbing.", "bad");
          tombol.disabled = true;
          try {
            const r = await q(SP().rpc("prgg_daftar_putuskan", { p_daftar: d.id, p_aksi: aksi, p_data: { pembimbing_id: fPemb.value, catatan: fCat.value.trim() } }));
            tutup();
            toast(aksi === "setujui" ? `Disetujui — kelompok ${r.kelompok_no} dibuat (PRGG I & II).` : aksi === "revisi" ? "Diminta revisi." : "Pengajuan ditolak.", "ok");
            (r.peringatan || []).forEach((w) => toast(w.pesan));
            onUbah && onUbah();
          } catch (e) { toast(pesanError(e), "bad"); tombol.disabled = false; }
        }
        dlg.classList.add("wide");
        dlg.addEventListener("close", () => dlg.classList.remove("wide"), { once: true });
        const calon = d.calon_pembimbing;
        const bCalon = calon && bebanBy[calon.id];
        isiUlang(dlg,
          h("div", { class: "dlg-body" }, h("h2", { text: d.judul || "(tema belum diisi)" }),
            h("p", { class: "muted small", text: `${d.sumber === "tema" ? "Dari tema dosen" : "Usulan mandiri"} · ketua ${d.ketua.nama} (${d.ketua.nim || "—"}) · ` +
              (d.diajukan_at ? `diajukan ${new Date(d.diajukan_at).toLocaleString("id-ID")}` : "belum diajukan") }),
            h("div", null, bdg(ST_DAFTAR, d.status), d.kelompok_no ? h("span", { class: "badge", style: { marginLeft: "6px" }, text: "Kelompok " + d.kelompok_no }) : null),
            d.deskripsi ? h("p", { style: { whiteSpace: "pre-wrap" }, text: d.deskripsi }) : null,
            h("h3", { class: "prgg-sub", text: "Anggota" }),
            h("ul", { class: "hb-peminat" }, d.anggota.map((x) => h("li", null, h("b", { text: x.nama }), h("small", { class: "muted", text: `${x.nim || ""}${x.ketua ? " · ketua" : ""}` }),
              h("span", { class: "spacer" }), h("span", { class: "badge " + (x.status === "diterima" ? "ok" : x.status === "diundang" ? "warn" : "dim"), text: x.status })))),
            h("h3", { class: "prgg-sub", text: "Dosen pembimbing" }),
            h("p", { class: "small", text: `Calon: ${nmDosen(calon)}` + (bCalon ? ` — saat ini membimbing ${bCalon.kelompok_bimbingan} kelompok PRGG periode ini, ${bCalon.usulan_menunggu} usulan menunggu, ${bCalon.tema_aktif} tema terbuka.` : "") }),
            h("div", { class: "form-grid" },
              h("div", { class: "field span-all" }, h("label", { text: diputus ? "Pembimbing" : "Tetapkan pembimbing (boleh dialihkan ke dosen lain)" }), fPemb),
              h("div", { class: "field span-all" }, h("label", { text: "Catatan untuk mahasiswa" }), fCat)),
            d.catatan_admin ? h("p", { class: "muted small", text: "Catatan sebelumnya: " + d.catatan_admin }) : null,
            h("p", { class: "muted small", text: "Setujui = kelompok PRGG dibuat di periode ini (nomor berikutnya) dengan pembimbing untuk PRGG I & II; penguji diatur di tab “Atur penilai”." })),
          h("div", { class: "dlg-foot", style: { flexWrap: "wrap" } },
            h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: tutup } }),
            !diputus || ["draf", "revisi"].includes(d.status) ? [
              h("button", { class: "btn btn-danger", type: "button", text: "Tolak", on: { click: (e) => putus("tolak", e.currentTarget) } }),
              h("button", { class: "btn btn-outline", type: "button", text: "Minta revisi", on: { click: (e) => putus("revisi", e.currentTarget) } })] : null,
            !diputus ? h("button", { class: "btn btn-primary", type: "button", text: "Setujui", on: { click: (e) => putus("setujui", e.currentTarget) } }) : null));
        dlg.oncancel = null;
        dlg.showModal();
      }

      /* tema dosen + bidding: centang peminat → tetapkan kelompok */
      function panelTemaAdmin() {
        const pilih = {}, ketuaSel = {}, pembSel = {};
        const ditempatkan = new Set(data.peserta.filter((p) => p.ditempatkan).map((p) => p.mahasiswa_id));
        const pesertaBy = Object.fromEntries(data.peserta.map((p) => [p.mahasiswa_id, p]));
        const temaBuka = data.tema.filter((t) => !t.daftar_id);
        temaBuka.forEach((t) => { pilih[t.id] = new Set(); });
        const kotak = {};
        const ringkas = h("p", { class: "muted small" });
        function segarRingkas() {
          const dipilih = new Set(Object.values(pilih).flatMap((s) => [...s]));
          const belum = data.peserta.filter((p) => !p.ditempatkan && !dipilih.has(p.mahasiswa_id)).length;
          ringkas.textContent = `${data.peserta.length} mahasiswa ber-bid · ${ditempatkan.size} sudah ditempatkan · ${dipilih.size} dicentang · ${belum} belum ditempatkan`;
        }
        function otomatis() {
          temaBuka.forEach((t) => pilih[t.id].clear());
          const terpakai = new Set();
          const maksPrio = Math.max(1, ...data.peserta.flatMap((p) => p.pilihan.map((x) => x.prioritas)));
          for (let pr = 1; pr <= maksPrio; pr++) {
            data.peserta.forEach((p) => {
              if (p.ditempatkan || terpakai.has(p.mahasiswa_id)) return;
              const x = p.pilihan.find((c) => c.prioritas === pr && c.status === "menunggu");
              if (!x || !pilih[x.tema_id]) return;
              const t = temaBuka.find((y) => y.id === x.tema_id);
              if (!t.aktif || pilih[t.id].size >= t.kuota) return;
              pilih[t.id].add(p.mahasiswa_id); terpakai.add(p.mahasiswa_id);
            });
          }
          temaBuka.forEach((t) => isiKartu(t));
          segarRingkas();
          toast(`Usulan otomatis: ${terpakai.size} mahasiswa dicentang sesuai prioritas & kuota. Periksa, lalu klik “Tetapkan kelompok” per tema.`);
        }
        function isiKartu(t) {
          const el = kotak[t.id];
          const s = pilih[t.id];
          const dipilihLain = new Set(temaBuka.filter((x) => x.id !== t.id).flatMap((x) => [...pilih[x.id]]));
          const calon = t.peminat.slice();
          [...s].forEach((id) => { if (!calon.find((c) => c.mahasiswa_id === id)) { const p = pesertaBy[id]; calon.push({ mahasiswa_id: id, nama: p ? p.nama : id, nim: p ? p.nim : "", prioritas: null, status: "menunggu" }); } });
          const daftarPeminat = h("ul", { class: "hb-peminat" }, calon.map((p) => {
            const tak = ditempatkan.has(p.mahasiswa_id) || dipilihLain.has(p.mahasiswa_id);
            const cb = h("input", { type: "checkbox", checked: s.has(p.mahasiswa_id), disabled: tak && !s.has(p.mahasiswa_id),
              "aria-label": `Pilih ${p.nama} untuk ${t.judul}`, on: { change: (e) => { if (e.target.checked) s.add(p.mahasiswa_id); else s.delete(p.mahasiswa_id); temaBuka.forEach(isiKartu); segarRingkas(); } } });
            return h("li", { class: p.status === "tidak" || (tak && !s.has(p.mahasiswa_id)) ? "tidak" : "" },
              h("label", null, cb, h("span", null, h("b", { text: p.nama }), " ", h("small", { class: "muted", text: p.nim || "" }))),
              p.prioritas ? h("span", { class: "badge " + (p.prioritas === 1 ? "" : "dim"), text: `Pilihan ${p.prioritas}` }) : h("span", { class: "badge dim", text: "ditambah admin" }),
              bdg(ST_BID, ditempatkan.has(p.mahasiswa_id) ? "diterima" : p.status === "tidak" ? "tidak" : "menunggu"),
              p.alasan ? h("span", { class: "hb-alasan", text: "“" + p.alasan + "”" }) : null);
          }));
          const lain = data.peserta.filter((p) => !p.ditempatkan && !s.has(p.mahasiswa_id) && !dipilihLain.has(p.mahasiswa_id) && !calon.find((c) => c.mahasiswa_id === p.mahasiswa_id));
          const fLain = lain.length ? h("select", { class: "input", "aria-label": `Tambah mahasiswa lain ke ${t.judul}`, on: { change: (e) => { if (e.target.value) { s.add(e.target.value); temaBuka.forEach(isiKartu); segarRingkas(); } } } },
            h("option", { value: "", text: "+ tambah mahasiswa lain yang belum ditempatkan…" }), lain.map((p) => h("option", { value: p.mahasiswa_id, text: `${p.nama} (${p.nim || "—"})` }))) : null;
          const ketuaOps = [...s];
          if (!ketuaOps.includes(ketuaSel[t.id])) ketuaSel[t.id] = ketuaOps[0] || "";
          const fKetua = h("select", { class: "input", disabled: !ketuaOps.length, "aria-label": `Ketua kelompok ${t.judul}`, on: { change: (e) => { ketuaSel[t.id] = e.target.value; } } },
            ketuaOps.length ? ketuaOps.map((id) => h("option", { value: id, selected: id === ketuaSel[t.id], text: (pesertaBy[id] || calon.find((c) => c.mahasiswa_id === id) || {}).nama || id }))
              : h("option", { value: "", text: "— centang mahasiswa dulu —" }));
          if (!pembSel[t.id]) pembSel[t.id] = t.dosen ? t.dosen.id : "";
          const fPemb = h("select", { class: "input", "aria-label": `Pembimbing ${t.judul}`, on: { change: (e) => { pembSel[t.id] = e.target.value; } } });
          api.dosenList().then((ds) => fPemb.replaceChildren(...ds.filter((x) => x.status !== "Nonaktif").map((x) => h("option", { value: x.orang_id, selected: x.orang_id === pembSel[t.id],
            text: `${x.kode_dosen || "—"} · ${x.nama_gelar || x.nama}${labelBeban(x.orang_id)}${t.dosen && x.orang_id === t.dosen.id ? " (pengusul)" : ""}` })))).catch(() => {});
          const btn = h("button", { class: "btn btn-primary btn-sm", type: "button", text: `Tetapkan kelompok (${s.size})`, disabled: !s.size, on: { click: async (e) => {
            const b = e.currentTarget;
            if (s.size > t.kuota && !(await dialog({ title: "Melebihi kuota?", body: `${s.size} mahasiswa untuk kuota ${t.kuota}. Tetap tetapkan?`, ok: "Tetapkan" }))) return;
            b.disabled = true;
            try {
              const r = await q(SP().rpc("prgg_tema_tetapkan", { p_tema: t.id, p_data: { mahasiswa: [...s], ketua_id: ketuaSel[t.id], pembimbing_id: pembSel[t.id] } }));
              toast(`Kelompok ${r.kelompok_no} ditetapkan untuk “${t.judul}”.`, "ok");
              (r.peringatan || []).forEach((w) => toast(w.pesan));
              onUbah && onUbah();
            } catch (err) { toast(pesanError(err), "bad"); b.disabled = false; }
          } } });
          isiUlang(el,
            h("div", { class: "kph-aksi" }, h("h3", { text: t.judul }), h("span", { class: "spacer" }), t.aktif ? null : h("span", { class: "badge dim", text: "Nonaktif" })),
            h("p", { class: "small", style: { margin: 0 }, text: `${nmDosen(t.dosen)} · kuota ${t.kuota}${t.kbk ? " · " + t.kbk : ""} · ${t.peminat.length} peminat` }),
            t.deskripsi ? h("p", { class: "muted small hb-desk", style: { margin: 0, whiteSpace: "pre-wrap" }, text: t.deskripsi }) : null,
            calon.length ? daftarPeminat : h("p", { class: "muted small", text: "Belum ada peminat." }), fLain,
            h("div", { class: "form-grid" }, h("div", { class: "field" }, h("label", { text: "Ketua" }), fKetua), h("div", { class: "field" }, h("label", { text: "Pembimbing" }), fPemb)),
            h("div", { class: "kph-aksi" },
              h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Ubah tema", on: { click: async () => { if (await temaDialog(t, P, true)) onUbah && onUbah(); } } }),
              h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Hapus", on: { click: async () => {
                if (!(await dialog({ title: "Hapus tema?", body: `${t.judul}${t.peminat.length ? ` — ${t.peminat.length} pilihan mahasiswa ikut terhapus.` : ""}`, ok: "Hapus", danger: true }))) return;
                try { await q(SP().rpc("prgg_tema_hapus", { p_id: t.id })); toast("Tema dihapus.", "ok"); onUbah && onUbah(); } catch (err) { toast(pesanError(err), "bad"); }
              } } }),
              h("span", { class: "spacer" }), btn));
        }
        const kartuBuka = temaBuka.map((t) => { kotak[t.id] = h("div", { class: "card" }); isiKartu(t); return kotak[t.id]; });
        const kartuTetap = data.tema.filter((t) => t.daftar_id).map((t) => h("div", { class: "card" },
          h("div", { class: "kph-aksi" }, h("h3", { text: t.judul }), h("span", { class: "spacer" }), h("span", { class: "badge ok", text: `Kelompok ${t.kelompok_no ?? "—"}` })),
          h("p", { class: "small", style: { margin: 0 }, text: `${nmDosen(t.dosen)} · ${t.peminat.filter((p) => p.status === "diterima").length} mahasiswa ditempatkan` }),
          h("div", { class: "kph-aksi" }, h("span", { class: "spacer" }),
            h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Batalkan penetapan", on: { click: async (e) => {
              const b = e.currentTarget;
              if (!(await dialog({ title: "Batalkan penetapan?", body: `Kelompok ${t.kelompok_no} (${t.judul}) dihapus dari penilaian PRGG dan pilihan mahasiswanya kembali “menunggu”. Hanya bisa selama belum ada nilai.`, ok: "Batalkan penetapan", danger: true }))) return;
              b.disabled = true;
              try { await q(SP().rpc("prgg_tema_batal", { p_tema: t.id })); toast("Penetapan dibatalkan.", "ok"); onUbah && onUbah(); } catch (err) { toast(pesanError(err), "bad"); b.disabled = false; }
            } } }))));
        segarRingkas();
        return h("div", null,
          h("div", { class: "toolbar" },
            h("button", { class: "btn btn-sm btn-outline", type: "button", text: "+ Tema atas nama dosen", on: { click: async () => { if (await temaDialog(null, P, true)) onUbah && onUbah(); } } }),
            temaBuka.length ? h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Isi otomatis (prioritas & kuota)", on: { click: otomatis } }) : null,
            h("span", { class: "grow" }), ringkas),
          data.tema.length ? null : h("div", { class: "empty", text: "Belum ada tema. Dosen memasang tema di SIPINTAS → PRGG → Tema PRGG saat “Dosen boleh memasang tema” dicentang, atau tambahkan atas nama dosen." }),
          kartuBuka.length ? h("div", { class: "hb-adm-tema" }, kartuBuka) : null,
          kartuTetap.length ? [h("h3", { class: "prgg-sub", text: `Sudah ditetapkan (${kartuTetap.length})` }), h("div", { class: "hb-adm-tema" }, kartuTetap)] : null);
      }

      function panelBeban() {
        const rows = beban.filter((b) => b.kelompok_bimbingan || b.usulan_menunggu || b.tema_aktif);
        return h("div", null,
          h("p", { class: "muted small", text: `Beban bimbingan PRGG di ${periode.nama}: kelompok yang dibimbing (PRGG I/II), usulan Tahap I yang menunggu dengan dosen ini sebagai calon, dan tema yang belum ditetapkan.` }),
          rows.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Dosen", "Kelompok dibimbing", "Usulan menunggu", "Tema terbuka"].map((x, i) => h("th", { class: i ? "num" : "", text: x })))),
            h("tbody", null, rows.map((b) => h("tr", null, h("td", null, h("b", { text: b.kode || "" }), " ", b.nama),
              h("td", { class: "num", text: b.kelompok_bimbingan }), h("td", { class: "num", text: b.usulan_menunggu }), h("td", { class: "num", text: b.tema_aktif }))))))
            : h("div", { class: "empty", text: "Belum ada beban bimbingan PRGG di periode ini." }));
      }

      bukaSub();
      return h("div", null, DRAF_DAFTAR(), atur, seg, isi);
    }

    /** Log bimbingan kelompok dari Hub Mahasiswa (formulir penilaian pembimbing / admin). */
    function kartuBimbinganDosen(kelompokId) {
      const box = h("div", { class: "card", hidden: true, style: { marginTop: "16px" } });
      (async () => {
        let r;
        try { r = await q(SP().rpc("prgg_bimbingan_kelompok", { p_kelompok: kelompokId })); } catch (_) { return; }
        if (!r) return;
        const isiLog = (log) => {
          isiUlang(box, h("div", { class: "kph-aksi" }, h("h2", { style: { margin: 0 }, text: "Log bimbingan (Hub Mahasiswa)" }), h("span", { class: "spacer" }),
            h("span", { class: "badge " + (log.some((l) => !l.diperiksa_at) ? "warn" : "ok"), text: `${log.filter((l) => !l.diperiksa_at).length} belum diperiksa` })),
          h("p", { class: "muted small", style: { margin: "4px 0 12px" }, text: "Dicatat mahasiswa di Hub Mahasiswa. Tandai “Sudah diperiksa” (opsional dengan catatan) — mahasiswa melihat catatan Anda." }),
          log.length ? h("ul", { class: "kph-log" }, log.slice().reverse().map((l) => {
            const fCat = h("input", { class: "input", maxlength: 2000, placeholder: "Catatan untuk mahasiswa (opsional)", "aria-label": "Catatan dosen" });
            return h("li", { class: l.diperiksa_at ? "diperiksa" : "" },
              h("div", { class: "kph-log-head" }, h("b", { text: tgl(l.tanggal) }), l.mk ? h("span", { class: "badge dim", text: l.mk }) : null,
                h("span", { class: "muted small", text: "· " + l.nama }), h("span", { style: { flex: 1 } }),
                l.diperiksa_at ? h("span", { class: "badge ok", text: "Diperiksa" }) : h("span", { class: "badge dim", text: "Belum diperiksa" })),
              h("div", { class: "kph-log-isi", text: l.topik }),
              l.link ? h("a", { href: l.link, target: "_blank", rel: "noopener noreferrer", class: "small", text: "Tautan ↗" }) : null,
              l.diperiksa_at ? h("div", { class: "kph-catatan" }, h("b", { text: `${l.diperiksa_oleh || "Dosen"} · ${new Date(l.diperiksa_at).toLocaleString("id-ID")}` }), l.catatan_dosen ? h("div", { text: l.catatan_dosen }) : null) : null,
              r.boleh_periksa ? h("div", { class: "kph-aksi", style: { marginTop: "8px" } },
                l.diperiksa_at ? h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Batalkan tanda diperiksa", on: { click: (e) => periksa(l, false, null, e.currentTarget) } })
                  : [fCat, h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Sudah diperiksa", on: { click: (e) => periksa(l, true, fCat.value, e.currentTarget) } })]) : null);
          })) : h("p", { class: "muted", text: "Belum ada catatan bimbingan." }));
          box.hidden = false;
        };
        async function periksa(l, ya, cat, tombol) {
          tombol.disabled = true;
          try { isiLog(await q(SP().rpc("prgg_bimbingan_periksa", { p_id: l.id, p_catatan: cat, p_periksa: ya }))); toast(ya ? "Ditandai sudah diperiksa." : "Tanda diperiksa dibatalkan.", "ok"); }
          catch (e) { toast(pesanError(e), "bad"); tombol.disabled = false; }
        }
        isiLog(r.bimbingan || []);
      })();
      return box;
    }

    /* ================================================================ HUB & ROUTER */
    async function jumlahMenunggu() {
      const rows = await q(SP().from("v_prgg_kartu").select("status,periode_dikunci"));
      return rows.filter((r) => r.status !== "final" && !r.periode_dikunci).length;
    }
    async function route(s) {
      if (!s.length) return viewBeranda();
      if (s[0] === "nilai" && s[1]) return viewNilai(s[1]);
      if (s[0] === "rekap") return viewRekap();
      if (s[0] === "admin") return viewAdmin();
      if (s[0] === "tema") return viewTema();
      return halamanError("Halaman tidak ditemukan", "Alamat yang Anda buka tidak tersedia.", h("a", { class: "btn btn-primary", href: KR(), text: "Ke PRGG" }));
    }
    return { route, jumlahMenunggu, sedangMengubah: () => dirty, batalUbah: () => { dirty = false; } };
  };
})();
