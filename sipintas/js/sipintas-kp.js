/* ==========================================================================
   SIPINTAS v2 — Modul Kerja Praktik (KP, Supabase)
   --------------------------------------------------------------------------
   * Dipanggil oleh sipintas.js (rute #/kp…) dengan objek bantu `api` — sama dengan KK/PRGG.
   * Satu kelompok = mahasiswa yang KP di instansi yang sama, dengan SATU dosen pembimbing.
   * Dua komponen nilai: Dosen Pembimbing 60% (6 CPMK) dan Pembimbing Instansi 40% (8 CPMK).
     Nilai instansi berasal dari Google Form (skala 1–10, dikonversi ×10) atau dokumen
     bukti; dosen pembimbing memuatnya ("Muat dari Google Form"), memeriksa, lalu mengirim.
   * Nilai hanya lewat RPC kp_kirim_nilai; daftar kelompok lewat RPC kp_impor_kelompok (CSV),
     respons form lewat webhook bertoken atau unggah CSV (kp_impor_respon). Keamanan di database.
   * DOM dibangun dengan textContent (tanpa innerHTML untuk data).
   ========================================================================== */
(function () {
  "use strict";
  /** Tanggal "YYYY-MM-DD" menurut jam perangkat (WIB), bukan UTC: toISOString() mundur sehari sebelum 07.00 WIB. */
  const tglLokal = (ms = Date.now()) => { const d = new Date(ms); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`; };

  window.SipintasKP = function buatModulKP(api) {
    const { h, $, $$, toast, dialog, pesanError, tampil, memuat, halamanError, kepala, kembali, pager, potong, f2, tgl, q, SP } = api;
    const KR = (p = "") => "#/kp" + p;
    const konfirmasiTinggalkan = api.konfirmasiTinggalkan || (async () => window.confirm("Perubahan belum disimpan. Lanjutkan?"));
    const F = () => api.flags();              // { isAdmin, isPantau, isDosen, lvl, me }
    const SINGKAT = { pembimbing: "Dosen", instansi: "Instansi" };
    const singkat = (k) => SINGKAT[k.kode || k] || (k.nama || k);
    const STATUS = { belum: ["Belum dinilai", "bad"], draf: ["Draf tersimpan", "warn"], final: ["Nilai terkirim", "ok"] };
    const STATUS_PERIODE = { persiapan: "Persiapan", berjalan: "Berjalan", selesai: "Selesai" };
    const LEVEL = ["Sangat baik · 80–100", "Baik · 70–79", "Cukup · 60–69", "Kurang · < 60"];
    const TAUTAN = [["link_proposal", "Proposal"], ["link_laporan", "Laporan"], ["link_poster", "Poster"]];
    const state = {};
    const isiUlang = (el, ...n) => el.replaceChildren(...n.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));
    const stK = (nama, awal) => (state[nama] ||= (typeof awal === "function" ? awal() : { ...awal }));
    const httpOk = (s) => /^https?:\/\//i.test(String(s || "").trim());
    let dirty = false;
    window.addEventListener("beforeunload", (e) => { if (dirty) { e.preventDefault(); e.returnValue = ""; } });

    /* ------------------------------------------------------------ data bersama */
    let periodeCache = null;
    async function daftarPeriode(segarkan = false) {
      if (!periodeCache || segarkan) {
        periodeCache = await q(SP().from("kp_periode").select("id,kode,nama,status,dikunci,semester,tanggal_mulai,tanggal_selesai,link_form_instansi,catatan,sumber").order("kode", { ascending: false }));
      }
      return periodeCache;
    }
    function periodeAktif(list) {
      let id = null;
      try { id = sessionStorage.getItem("sipintas.kp.periode"); } catch (_) { /* abaikan */ }
      return list.find((p) => p.id === id) || list.find((p) => p.status === "berjalan") || list[0] || null;
    }
    function simpanPeriode(id) { try { sessionStorage.setItem("sipintas.kp.periode", id); } catch (_) { /* abaikan */ } }
    function pilihPeriode(list, aktif, onChange) {
      return h("select", { class: "input", "aria-label": "Periode KP", style: { width: "auto", minWidth: "200px" },
        on: { change: (e) => { simpanPeriode(e.target.value); onChange(); } } },
        list.map((p) => h("option", { value: p.id, selected: aktif && p.id === aktif.id,
          text: `${p.nama}${p.dikunci ? " · dikunci" : p.status === "berjalan" ? " · berjalan" : ""}` })));
    }
    const komponenPeriode = (periodeId) => q(SP().from("v_kp_komponen").select("*").eq("periode_id", periodeId).order("urutan"));
    async function butirKomponen(komp) {
      if (!komp.length) return [];
      return q(SP().from("kp_butir").select("id,komponen_id,no,pi,clo,uraian,rubrik,label_form,bobot").in("komponen_id", komp.map((k) => k.id)).order("no"));
    }
    const badgeStatus = (s) => h("span", { class: "badge " + STATUS[s][1], text: STATUS[s][0] });
    const rentang = (k) => k.tanggal_mulai || k.tanggal_selesai
      ? `${tgl(k.tanggal_mulai)} – ${tgl(k.tanggal_selesai)}${k.durasi_hari ? ` (${k.durasi_hari} hari)` : ""}` : "—";
    const judulKP = (k) => k.judul_realisasi || k.judul_usulan || "";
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
    async function salin(teks, pesan = "Disalin.") {
      try { await navigator.clipboard.writeText(teks); toast(pesan, "ok"); }
      catch (_) { toast("Tidak dapat menyalin otomatis; pilih teks lalu salin manual.", "bad"); }
    }
    /** Status gabungan kelompok dari status komponen. */
    function statusGabung(pen) {
      const st = (pen || []).map((p) => p.status);
      if (st.length && st.every((s) => s === "final")) return "final";
      if (st.length && st.every((s) => s === "belum")) return "belum";
      return "draf";
    }

    /* ================================================================ PENILAIAN SAYA */
    async function viewBeranda() {
      const { isDosen, isAdmin, isPantau } = F();
      if (!isDosen) {
        if (isAdmin) return (location.hash = KR("/admin"));
        if (isPantau) return (location.hash = KR("/rekap"));
        return halamanError("Belum ada akses Kerja Praktik", "Akun Anda tidak memiliki peran dosen pembimbing, admin, atau pemantau KP.",
          h("a", { class: "btn btn-primary", href: "#/", text: "Ke beranda SIPINTAS" }));
      }
      memuat();
      let [periode, kartu] = await Promise.all([daftarPeriode(), q(SP().from("v_kp_kartu").select("*"))]);
      if (kartu.some((k) => !periode.some((p) => p.id === k.periode_id))) periode = await daftarPeriode(true);
      const adaKartu = periode.filter((p) => kartu.some((k) => k.periode_id === p.id));
      const aktif = periodeAktif(adaKartu.length ? adaKartu : periode);
      const rows = kartu.filter((k) => aktif && k.periode_id === aktif.id).sort((a, b) => a.no - b.no);
      const s = stK("beranda", { saring: "", page: 1, size: 9 });
      const perluSaya = (r) => !r.periode_dikunci && (r.penilaian || []).some((p) => p.dibuka && p.status !== "final");
      const perlu = rows.filter(perluSaya);
      const nPen = (kode, st) => rows.filter((r) => (r.penilaian || []).some((p) => p.komponen === kode && p.status === st)).length;
      const mhs = rows.reduce((a, r) => a + r.jumlah_anggota, 0);
      const respon = rows.reduce((a, r) => a + r.jumlah_respon_form, 0);

      const head = kepala("Kerja Praktik · Penilaian Saya", "Penilaian Kerja Praktik",
        !rows.length ? "Belum ada kelompok KP yang Anda bimbing pada periode ini."
          : perlu.length ? `Ada ${perlu.length} kelompok yang menunggu penilaian Anda.` : "Semua penilaian Anda sudah terkirim. Terima kasih!",
        adaKartu.length > 1 ? pilihPeriode(adaKartu, aktif, viewBeranda) : (aktif ? h("span", { class: "badge dim", text: aktif.nama }) : null));
      const stats = h("div", { class: "stats" },
        h("div", { class: "stat" }, h("b", { text: rows.length }), h("span", { text: "Kelompok bimbingan" })),
        h("div", { class: "stat" + (nPen("pembimbing", "final") < rows.length ? " warn" : "") }, h("b", { text: `${nPen("pembimbing", "final")}/${rows.length}` }), h("span", { text: "Nilai dosen terkirim" })),
        h("div", { class: "stat" + (nPen("instansi", "final") < rows.length ? " warn" : "") }, h("b", { text: `${nPen("instansi", "final")}/${rows.length}` }), h("span", { text: "Nilai instansi terkirim" })),
        h("div", { class: "stat" }, h("b", { text: `${respon}/${mhs}` }), h("span", { text: "Respons form instansi masuk" })));
      const isi = h("div");
      const fSaring = h("select", { class: "input", "aria-label": "Saring kelompok", style: { width: "auto" },
        on: { change: (e) => { s.saring = e.target.value; s.page = 1; isiDaftar(); } } },
        [["", "Semua kelompok"], ["perlu", "Perlu penilaian"], ["final", "Sudah lengkap"]].map(([k, v]) => h("option", { value: k, text: v, selected: s.saring === k })));
      function isiDaftar() {
        const list = rows.filter((r) => !s.saring || (s.saring === "perlu" ? perluSaya(r) : statusGabung(r.penilaian) === "final"));
        if (!list.length) return isiUlang(isi, h("div", { class: "empty", text: rows.length ? "Tidak ada kelompok pada saringan ini." : "Belum ada kelompok yang Anda bimbing." }));
        isiUlang(isi, h("div", { class: "grid grid-2" }, potong(list, s).map(kartuKelompok)),
          list.length > s.size ? pager(list.length, s, isiDaftar, [9, 18, 36]) : null);
      }
      const { isAdmin: adm, isPantau: pan } = F();
      const lain = (adm || pan) ? h("p", { class: "muted small", style: { marginTop: "18px" } }, "Anda juga dapat membuka ",
        pan ? h("a", { href: KR("/rekap"), text: "rekap nilai" }) : null, pan && adm ? " dan " : "",
        adm ? h("a", { href: KR("/admin"), text: "halaman admin KP" }) : null, ".") : null;
      tampil(head, aktif && aktif.dikunci ? h("div", { class: "notice info", text: "Periode ini sudah dikunci; nilai hanya dapat dilihat." }) : null,
        stats, rows.length ? h("div", { class: "toolbar" }, fSaring) : null, isi, lain);
      isiDaftar();
    }

    function kartuKelompok(r) {
      const st = statusGabung(r.penilaian);
      const sk = { belum: "todo", draf: "draft", final: "done" }[st];
      const aktifAng = (r.anggota || []).filter((a) => a.status === "aktif");
      return h("article", { class: `card exam kk-card kp-card s-${sk}` },
        h("div", { class: "exam-top" }, badgeStatus(st), h("span", { class: "badge dim", text: r.periode_nama })),
        h("div", null, h("h3", { text: `Kelompok ${r.no}` }),
          h("p", { class: "kp-instansi", text: r.instansi || "Instansi belum diisi" }),
          judulKP(r) ? h("p", { class: "prgg-judul", title: judulKP(r), text: judulKP(r) }) : null),
        h("ol", { class: "kk-anggota" }, (r.anggota || []).map((a) => h("li", { class: a.status === "mundur" ? "mundur" : "" },
          h("span", { text: a.nama }), h("small", { text: a.nim + (a.status === "mundur" ? " · mundur" : "") }),
          a.status === "aktif" && a.respon_form ? h("span", { class: "kp-form-ok", title: "Respons Google Form instansi sudah masuk", text: "form ✓" }) : null))),
        h("div", { class: "meta" }, h("span", null, "Pelaksanaan: ", h("b", { text: rentang(r) }))),
        h("div", { class: "kp-komp" }, (r.penilaian || []).map((p) => h("a", { class: "kp-komp-item", href: KR(`/nilai/${p.penilaian_id}`) },
          h("span", { class: "kp-komp-nama", text: p.peran || p.nama }),
          badgeStatus(p.status),
          h("span", { class: "kk-bar", title: `${p.terisi} dari ${p.perlu} skor terisi` },
            h("i", { style: { width: (p.perlu ? Math.round(100 * p.terisi / p.perlu) : 0) + "%" } }), h("span", { text: `${p.terisi}/${p.perlu}` }))))),
        h("div", { class: "split" },
          h("span", { class: "muted small", text: aktifAng.length ? `Form instansi: ${r.jumlah_respon_form}/${aktifAng.length} mahasiswa` : "" }),
          h("div", { class: "actions" }, (r.penilaian || []).map((p) => {
            const kunci = r.periode_dikunci || p.status === "final" || !p.dibuka;
            return h("a", { class: "btn btn-sm " + (kunci ? "btn-outline" : "btn-primary"), href: KR(`/nilai/${p.penilaian_id}`),
              text: (kunci ? "Lihat " : p.status === "belum" ? "Nilai " : "Lanjutkan ") + singkat(p.komponen) });
          }))));
    }

    /* ================================================================ DATA KELOMPOK (pembimbing/admin) */
    async function ubahKelompokDialog(kel, anggota, onSimpan) {
      const fInst = h("input", { class: "input", value: kel.instansi || "", maxlength: 300 });
      const fAlamat = h("input", { class: "input", value: kel.alamat_instansi || "", maxlength: 500 });
      const fKontak = h("input", { class: "input", value: kel.kontak_instansi || "", maxlength: 300, placeholder: "nama & no. telp contact person" });
      const fMulai = h("input", { class: "input", type: "date", value: kel.tanggal_mulai || "" });
      const fSelesai = h("input", { class: "input", type: "date", value: kel.tanggal_selesai || "" });
      const fUsul = h("textarea", { class: "input", rows: 2, value: kel.judul_usulan || "", maxlength: 500 });
      const fReal = h("textarea", { class: "input", rows: 2, value: kel.judul_realisasi || "", maxlength: 500 });
      const fLink = Object.fromEntries(TAUTAN.map(([kol]) => [kol, h("input", { class: "input", type: "url", placeholder: "https://drive.google.com/…", value: kel[kol] || "" })]));
      const fKet = Object.fromEntries(anggota.map((a) => [a.mahasiswa_id, h("input", { class: "input", value: a.keterangan || "", placeholder: "mis. pindah tempat KP", "aria-label": "Keterangan " + a.nama })]));
      const ok = await formDialog(`Data KP · Kelompok ${kel.no}`, "Tanggal dalam format kalender; tautan harus diawali https://. Kosongkan untuk menghapus.",
        [["Instansi tempat KP", fInst, true], ["Alamat instansi", fAlamat, true], ["Kontak instansi / contact person", fKontak, true], ["Tanggal mulai", fMulai], ["Tanggal selesai", fSelesai],
          ["Judul usulan", fUsul, true], ["Judul realisasi", fReal, true], ...TAUTAN.map(([kol, l]) => ["Tautan " + l, fLink[kol]]),
          ...anggota.map((a) => [`Keterangan · ${a.nama}`, fKet[a.mahasiswa_id], true])], "Simpan",
        () => {
          const salah = TAUTAN.find(([kol]) => fLink[kol].value.trim() && !httpOk(fLink[kol].value));
          if (salah) { toast(`Tautan ${salah[1]} harus diawali http:// atau https://`, "bad"); return false; }
          if (fMulai.value && fSelesai.value && fSelesai.value < fMulai.value) { toast("Tanggal selesai tidak boleh sebelum tanggal mulai.", "bad"); return false; }
          return true;
        }, true);
      if (!ok) return false;
      const data = { instansi: fInst.value.trim(), alamat_instansi: fAlamat.value.trim(), kontak_instansi: fKontak.value.trim(), tanggal_mulai: fMulai.value, tanggal_selesai: fSelesai.value,
        judul_usulan: fUsul.value.trim(), judul_realisasi: fReal.value.trim() };
      TAUTAN.forEach(([kol]) => { data[kol] = fLink[kol].value.trim(); });
      const ket = {};
      anggota.forEach((a) => { const v = fKet[a.mahasiswa_id].value.trim(); if (v !== (a.keterangan || "")) ket[a.mahasiswa_id] = v; });
      if (Object.keys(ket).length) data.keterangan = ket;
      try {
        await q(SP().rpc("kp_simpan_kelompok", { p_kelompok_id: kel.id, p_data: data }));
        toast("Data KP disimpan.", "ok"); onSimpan && onSimpan(); return true;
      } catch (e) { toast(pesanError(e), "bad"); return false; }
    }

    /* ================================================================ FORMULIR NILAI */
    async function viewNilai(penilaianId) {
      memuat();
      const { isAdmin, isPantau, me } = F();
      const pen = (await q(SP().from("v_kp_penilaian").select("*").eq("id", penilaianId)))[0];
      if (!pen) return halamanError("Penilaian tidak ditemukan", "Data ini tidak ada atau Anda tidak memiliki akses.", h("a", { class: "btn btn-primary", href: KR(), text: "Kembali" }));
      const milikSaya = pen.pembimbing_id === me.orang_id;
      const modeAdmin = !milikSaya;
      if (modeAdmin && !isAdmin && !isPantau) return halamanError("Tidak diizinkan", "Anda bukan dosen pembimbing kelompok ini.");
      const instansi = pen.komponen_kode === "instansi";
      const [komp, anggota, nilai, periode, kelRows, semuaPen, penilaiIns, respon] = await Promise.all([
        q(SP().from("v_kp_komponen").select("*").eq("id", pen.komponen_id)),
        q(SP().from("v_kp_anggota").select("mahasiswa_id,nim,nama,status,urutan,keterangan").eq("kelompok_id", pen.kelompok_id).order("urutan")),
        q(SP().from("kp_nilai").select("mahasiswa_id,butir_id,skor").eq("penilaian_id", penilaianId)),
        q(SP().from("kp_periode").select("id,nama,kode,dikunci,link_form_instansi").eq("id", pen.periode_id).single()),
        q(SP().from("v_kp_kelompok").select("*").eq("id", pen.kelompok_id)),
        q(SP().from("v_kp_penilaian").select("id,komponen_kode,komponen_nama,komponen_urutan,peran_penilai,bobot,status").eq("kelompok_id", pen.kelompok_id).order("komponen_urutan")),
        instansi ? q(SP().from("kp_penilai_instansi").select("*").eq("penilaian_id", penilaianId)) : Promise.resolve([]),
        instansi ? q(SP().rpc("kp_respon_kelompok", { p_kelompok_id: pen.kelompok_id })) : Promise.resolve([]),
      ]);
      const kp = komp[0] || {};
      const butir = await butirKomponen([{ id: pen.komponen_id }]);
      const kel = kelRows[0] || { id: pen.kelompok_id, no: pen.kelompok_no, instansi: pen.instansi };
      const bisaUbah = !periode.dikunci && !pen.dikunci && (milikSaya ? pen.dibuka : isAdmin);
      const bisaUbahKel = !periode.dikunci && (isAdmin || milikSaya);
      const kembaliKe = modeAdmin ? KR(isAdmin ? "/admin" : "/rekap") : KR();
      const lama = {};
      nilai.forEach((n) => { lama[n.mahasiswa_id + "|" + n.butir_id] = n.skor; });
      const aktif = anggota.filter((a) => a.status === "aktif");
      const sumBobot = butir.reduce((a, b) => a + Number(b.bobot), 0);
      const pinsBy = Object.fromEntries(penilaiIns.map((x) => [x.mahasiswa_id, x]));
      const responBy = Object.fromEntries((respon || []).map((x) => [x.mahasiswa_id, x.respon || []]));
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
            value: lama[k] ?? "", readOnly: !bisaUbah, "aria-label": `Skor ${b.clo || "CPMK-" + b.no} untuk ${a.nama}`,
            on: { input: () => { dirty = true; el.classList.remove("kp-dari-form"); hitung(); }, keydown: (e) => pindahFokus(e, b, a) } });
          inp[k] = el;
          return h("td", { class: "kk-cell" }, el);
        });
        const samakan = bisaUbah && aktif.length > 1 ? h("button", { type: "button", class: "btn btn-ghost btn-sm kk-same", title: "Salin skor pertama yang terisi ke semua anggota",
          text: "Samakan", on: { click: () => {
            const src = aktif.map((a) => inp[a.mahasiswa_id + "|" + b.id].value).find((v) => v !== "");
            if (src === undefined) return toast("Isi dulu skor salah satu mahasiswa pada baris ini.");
            aktif.forEach((a) => { inp[a.mahasiswa_id + "|" + b.id].value = src; }); dirty = true; hitung();
          } } }) : null;
        return h("tr", null,
          h("th", { class: "kk-butir", scope: "row" },
            h("div", { class: "kk-butir-head" }, h("span", { class: "badge", text: b.clo || "CPMK-" + b.no }),
              b.pi ? h("span", { class: "muted small", text: (instansi ? "SO " : "PI ") + b.pi }) : null, samakan),
            h("div", { class: "kk-uraian", text: b.uraian }),
            instansi && b.label_form ? h("div", { class: "muted small", text: "Google Form: " + b.label_form.replace(/^Materi Penilaian:\s*/i, "") }) : null, rub),
          sel);
      });
      const kakiNilai = h("tr", { class: "kk-foot" }, h("th", { scope: "row", text: `Nilai ${singkat(pen.komponen_kode).toLowerCase()} (rerata, 0–100)` }),
        anggota.map((a) => { const el = h("b", { text: "—" }); kolNilai[a.mahasiswa_id] = el; return h("td", { class: "num" }, el); }));
      const kakiKontrib = h("tr", { class: "kk-foot" }, h("th", { scope: "row", text: `Kontribusi ke nilai akhir (bobot ${Number(kp.bobot || 0)}%)` }),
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
          kolKontrib[a.mahasiswa_id].textContent = lengkap ? f2(Number(kp.bobot) * (sb / sumBobot) / 100) : "—";
        });
        return { skor, terisi, total: aktif.length * butir.length, salah };
      }
      function hitung() { const r = bacaSkor(); terisiEl.textContent = `${r.terisi}/${r.total}`; return r; }

      // --- pembimbing instansi per mahasiswa (komponen instansi)
      const fIns = {};
      const tabelIns = instansi ? (() => {
        const rows = aktif.map((a) => {
          const x = pinsBy[a.mahasiswa_id] || {};
          const f = {
            nama: h("input", { class: "input", value: x.nama || "", readOnly: !bisaUbah, placeholder: "Nama pembimbing di instansi", "aria-label": "Nama pembimbing instansi " + a.nama }),
            email: h("input", { class: "input", type: "email", value: x.email || "", readOnly: !bisaUbah, placeholder: "email (opsional)", "aria-label": "Email pembimbing instansi " + a.nama }),
            tanggal: h("input", { class: "input", type: "date", value: x.tanggal || "", readOnly: !bisaUbah, "aria-label": "Tanggal penilaian instansi " + a.nama }),
            link_bukti: h("input", { class: "input", type: "url", value: x.link_bukti || "", readOnly: !bisaUbah, placeholder: "https://… (bukti penilaian)", "aria-label": "Tautan bukti " + a.nama }),
            respon_id: x.respon_id || null,
          };
          f.sumber = h("span", { class: "small " + (f.respon_id ? "kp-form-ok" : "muted"), text: f.respon_id ? "Google Form" : "Manual" });
          Object.entries(f).forEach(([k, el]) => { if (el && el.tagName === "INPUT") el.addEventListener("input", () => { dirty = true; }); });
          fIns[a.mahasiswa_id] = f;
          return h("tr", null, h("td", null, h("b", { text: a.nama }), h("div", { class: "muted small", text: a.nim })),
            h("td", null, f.nama), h("td", null, f.email), h("td", null, f.tanggal), h("td", null, f.link_bukti), h("td", null, f.sumber));
        });
        const samakan = bisaUbah && aktif.length > 1 ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Samakan dengan baris pertama",
          on: { click: () => {
            const src = fIns[aktif[0].mahasiswa_id];
            aktif.slice(1).forEach((a) => ["nama", "email", "tanggal", "link_bukti"].forEach((k) => { if (!fIns[a.mahasiswa_id][k].value) fIns[a.mahasiswa_id][k].value = src[k].value; }));
            dirty = true; toast("Kolom kosong diisi dari baris pertama.");
          } } }) : null;
        return h("div", { class: "card", style: { marginTop: "16px" } },
          h("div", { class: "split" }, h("h2", { text: "Pembimbing instansi (per mahasiswa)" }), samakan),
          h("p", { class: "muted small", text: "Nama wajib diisi sebelum nilai dikirim. Tautan bukti = scan/foto formulir penilaian dari instansi (bila tidak lewat Google Form)." }),
          h("div", { class: "table-wrap" }, h("table", { class: "data kp-ins" },
            h("thead", null, h("tr", null, ["Mahasiswa", "Nama pembimbing instansi *", "Email", "Tanggal menilai", "Tautan bukti", "Sumber"].map((t) => h("th", { text: t })))),
            h("tbody", null, rows))));
      })() : null;

      // --- respons Google Form
      const nRespon = aktif.filter((a) => (responBy[a.mahasiswa_id] || []).length).length;
      function muatForm() {
        let n = 0;
        aktif.forEach((a) => {
          const r = (responBy[a.mahasiswa_id] || [])[0];
          if (!r) return;
          butir.forEach((b) => {
            const v = r.skor && r.skor[b.id];
            if (v !== undefined && v !== null) { const el = inp[a.mahasiswa_id + "|" + b.id]; el.value = String(v); el.classList.add("kp-dari-form"); }
          });
          const f = fIns[a.mahasiswa_id];
          if (f) {
            if (r.nama_penilai) f.nama.value = r.nama_penilai;
            if (r.email_penilai) f.email.value = r.email_penilai;
            if (r.dikirim_at) f.tanggal.value = String(r.dikirim_at).slice(0, 10);
            f.respon_id = r.id;
            f.sumber.textContent = "Google Form"; f.sumber.className = "small kp-form-ok";
          }
          n++;
        });
        dirty = true; hitung();
        toast(n ? `Skor ${n} mahasiswa dimuat dari Google Form (skor form × ${Number(100 / Number(kp.skala_respon || 10)).toFixed(0)}). Periksa lalu simpan/kirim.` : "Belum ada respons Google Form untuk anggota kelompok ini.", n ? "ok" : "");
      }
      const panelForm = instansi ? h("div", { class: "card kp-formbox" },
        h("div", { class: "split" },
          h("div", null, h("h2", { style: { marginBottom: "2px" }, text: "Respons Google Form pembimbing instansi" }),
            h("span", { class: "muted small", text: `${nRespon} dari ${aktif.length} mahasiswa sudah dinilai lewat form · skala form 1–${Number(kp.skala_respon || 10)} (dikonversi ke 0–100)` })),
          bisaUbah ? h("button", { class: "btn btn-primary", type: "button", disabled: !nRespon, text: "Muat dari Google Form", on: { click: muatForm } }) : null),
        periode.link_form_instansi ? h("p", { class: "small", style: { margin: "10px 0 0" } }, "Tautan form untuk pembimbing instansi: ",
          h("a", { href: periode.link_form_instansi, target: "_blank", rel: "noopener noreferrer", text: periode.link_form_instansi }), " ",
          h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Salin", on: { click: () => salin(periode.link_form_instansi, "Tautan form disalin.") } })) : null,
        nRespon ? h("details", { class: "kp-respon", style: { marginTop: "10px" } }, h("summary", { text: "Lihat isi respons (keterampilan khusus & saran)" }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Mahasiswa", "Dikirim", "Pembimbing instansi", "Skor form", "Keterampilan khusus", "Saran"].map((t) => h("th", { text: t })))),
            h("tbody", null, aktif.flatMap((a) => (responBy[a.mahasiswa_id] || []).map((r, i) => h("tr", null,
              h("td", null, h("b", { text: a.nama }), i ? h("div", { class: "muted small", text: "respons lama" }) : (responBy[a.mahasiswa_id].length > 1 ? h("div", { class: "muted small", text: "terbaru (dipakai)" }) : null)),
              h("td", { class: "small nowrap", text: r.dikirim_at ? tgl(String(r.dikirim_at).slice(0, 10)) : "—" }),
              h("td", { class: "small" }, h("div", { text: r.nama_penilai || "—" }), h("div", { class: "muted", text: r.email_penilai || "" })),
              h("td", { class: "small nowrap", text: (r.skor_asli || []).join(" · ") }),
              h("td", { class: "small", text: r.keterampilan_khusus || "—" }), h("td", { class: "small", text: r.saran || "—" })))))))) : null) : null;

      const fTanggal = h("input", { class: "input", type: "date", value: pen.tanggal || "", readOnly: !bisaUbah, style: { maxWidth: "200px" } });
      function bacaPenilai(final) {
        if (!instansi) return { data: null, galat: null };
        const data = {};
        for (const a of aktif) {
          const f = fIns[a.mahasiswa_id];
          const nama = f.nama.value.trim(), link = f.link_bukti.value.trim(), email = f.email.value.trim();
          if (final && !nama) return { galat: `Nama pembimbing instansi untuk ${a.nama} wajib diisi.` };
          if (link && !httpOk(link)) return { galat: `Tautan bukti ${a.nama} harus diawali http:// atau https://` };
          if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return { galat: `Email pembimbing instansi ${a.nama} tidak valid.` };
          data[a.mahasiswa_id] = { nama, email, tanggal: f.tanggal.value || "", link_bukti: link, respon_id: f.respon_id || "" };
        }
        return { data, galat: null };
      }
      async function kirim(final) {
        const r = hitung();
        if (r.salah) return toast("Ada skor di luar 0–100. Perbaiki kotak yang berwarna merah.", "bad");
        if (final && r.terisi < r.total) return toast(`Masih ada ${r.total - r.terisi} skor kosong. Lengkapi semua CPMK untuk semua anggota.`, "bad");
        const pi = bacaPenilai(final);
        if (pi.galat) return toast(pi.galat, "bad");
        if (!final && r.terisi === 0 && !nilai.length && !instansi) return toast("Belum ada skor yang diisi.");
        if (final) {
          const ok = await dialog({ title: "Kirim & kunci nilai?",
            body: `Nilai ${pen.peran_penilai || pen.komponen_nama} untuk Kelompok ${pen.kelompok_no} (${aktif.length} mahasiswa) akan dikirim dan dikunci. Perubahan setelah ini memerlukan bantuan admin KP.`,
            ok: "Ya, kirim nilai" });
          if (!ok) return;
        }
        try {
          btns.forEach((b) => (b.disabled = true));
          await q(SP().rpc("kp_kirim_nilai", { p_penilaian_id: penilaianId, p_skor: r.skor, p_final: final, p_tanggal: fTanggal.value || null, p_penilai: pi.data }));
          dirty = false;
          let pesanEmail = "";
          if (final && pen.komponen_kode === "pembimbing") {   // email terima kasih (bila dinyalakan admin KP) — hanya info
            const em = await q(SP().rpc("kp_email_status_penilaian", { p_penilaian_id: penilaianId })).catch(() => null);
            if (em && em.antre) pesanEmail = ` Email terima kasih berisi rekap penilaian akan dikirim ke ${em.kepada}.`;
          }
          toast(final ? "Nilai terkirim dan dikunci." + pesanEmail : "Draf tersimpan.", "ok");
          if (final) location.hash = kembaliKe; else viewNilai(penilaianId);
        } catch (e) { toast(pesanError(e), "bad"); btns.forEach((b) => (b.disabled = false)); }
      }
      async function bukaKunci() {
        const alasan = await dialog({ title: "Buka kunci nilai?", body: `Nilai ${pen.peran_penilai} Kelompok ${pen.kelompok_no} akan dapat diubah lagi.`,
          ok: "Buka kunci", danger: true, input: { label: "Alasan (wajib, tercatat)", required: true } });
        if (!alasan) return;
        try { await q(SP().rpc("kp_buka_kunci", { p_penilaian_id: penilaianId, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); viewNilai(penilaianId); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      const btnDraf = h("button", { class: "btn btn-outline", type: "button", text: "Simpan draf", on: { click: () => kirim(false) } });
      const btnKirim = h("button", { class: "btn btn-primary", type: "button", text: "Kirim & kunci nilai", on: { click: () => kirim(true) } });
      const btnCetak = h("button", { class: "btn btn-ghost", type: "button", text: "Cetak", on: { click: () => window.print() } });
      const btns = [btnDraf, btnKirim];
      const status = periode.dikunci ? h("div", { class: "notice info", text: "Periode KP ini sudah dikunci; nilai hanya dapat dilihat." })
        : pen.dikunci ? h("div", { class: "notice ok" }, `Nilai sudah terkirim dan terkunci${pen.dikirim_at ? " pada " + tgl(pen.dikirim_at.slice(0, 10)) : ""}.`,
            isAdmin ? h("button", { class: "btn btn-sm btn-danger", type: "button", style: { marginLeft: "auto" }, text: "Buka kunci", on: { click: bukaKunci } }) : " Hubungi admin KP bila perlu koreksi.")
          : !bisaUbah ? h("div", { class: "notice warn", text: milikSaya ? "Penilaian komponen ini belum dibuka oleh admin KP." : "Hanya admin KP yang dapat mengisi nilai atas nama dosen pembimbing." })
            : pen.status === "draf" ? h("div", { class: "notice info", text: "Draf tersimpan. Lengkapi lalu kirim untuk mengunci nilai." }) : null;
      const catatan = pen.catatan ? h("div", { class: "notice warn", style: { whiteSpace: "pre-wrap" }, text: pen.catatan }) : null;
      const tabs = h("div", { class: "tabs kp-tabs", role: "tablist" }, semuaPen.map((p) =>
        h("a", { role: "tab", class: p.id === penilaianId ? "active" : "", "aria-selected": String(p.id === penilaianId), href: KR(`/nilai/${p.id}`) },
          `${p.peran_penilai || p.komponen_nama} · ${Number(p.bobot)}%`, h("span", { class: "count" + (p.status === "final" ? "" : " warn"), text: STATUS[p.status][0] }))));
      const anggotaInfo = h("ul", { class: "kp-ket" }, anggota.map((a) => h("li", { class: a.status === "mundur" ? "mundur" : "" },
        h("span", { text: `${a.nama} (${a.nim})` }), a.status === "mundur" ? h("span", { class: "badge dim", text: "mundur" }) : null,
        a.keterangan ? h("small", { class: "muted", text: " — " + a.keterangan }) : null)));

      tampil(
        kembali(kembaliKe, modeAdmin ? (isAdmin ? "Kembali ke admin KP" : "Kembali ke rekap") : "Kembali ke daftar penilaian"),
        kepala(`Kerja Praktik · Kelompok ${pen.kelompok_no}`, kel.instansi || `Kelompok ${pen.kelompok_no}`,
          `${periode.nama} · Dosen pembimbing: ${pen.pembimbing_nama || "—"}`,
          modeAdmin && bisaUbah ? h("span", { class: "mode-admin", text: "Mode admin: input atas nama dosen pembimbing" }) : null),
        h("div", { class: "card" },
          h("dl", { class: "kv" },
            h("dt", { text: "Instansi" }), h("dd", null, h("span", { class: "prgg-judul-full", text: kel.instansi || "— belum diisi —" }),
              kel.alamat_instansi ? h("div", { class: "muted small", text: kel.alamat_instansi }) : null,
              kel.kontak_instansi ? h("div", { class: "muted small", text: "Kontak: " + kel.kontak_instansi }) : null),
            h("dt", { text: "Pelaksanaan" }), h("dd", { text: rentang(kel) }),
            h("dt", { text: "Judul usulan" }), h("dd", { text: kel.judul_usulan || "—" }),
            h("dt", { text: "Judul realisasi" }), h("dd", null, h("span", { text: kel.judul_realisasi || "—" }),
              bisaUbahKel ? h("button", { class: "btn btn-ghost btn-sm", type: "button", style: { marginLeft: "8px" }, text: "Ubah data KP",
                on: { click: async () => { if (dirty && !(await konfirmasiTinggalkan({ ok: "Buka tanpa menyimpan", body: "Skor yang Anda ubah belum disimpan dan akan hilang bila data KP dibuka sekarang." }))) return; if (await ubahKelompokDialog(kel, anggota)) { dirty = false; viewNilai(penilaianId); } } } }) : null),
            h("dt", { text: "Dokumen" }), h("dd", null, tautanKelompok(kel)),
            h("dt", { text: "Anggota" }), h("dd", null, anggotaInfo),
            h("dt", { text: "Tanggal penilaian" }), h("dd", null, bisaUbah ? fTanggal : tgl(pen.tanggal)),
            h("dt", { text: "Bobot" }), h("dd", { text: `${Number(kp.bobot || 0)}% dari nilai akhir KP (Dosen Pembimbing 60% · Pembimbing Instansi 40%)` }),
            h("dt", { text: "Skala" }), h("dd", { text: `Setiap CPMK 0–100 (Sangat baik 80–100 · Baik 70–79 · Cukup 60–69 · Kurang < 60). Nilai = rerata ${butir.length} CPMK.` }))),
        h("div", { style: { marginTop: "16px" } }, tabs),
        h("div", null, status, catatan),
        panelForm,
        bisaUbah ? h("p", { class: "muted small", style: { margin: "8px 0" }, text: "Tips: Enter pindah ke CPMK berikutnya; tombol “Samakan” menyalin skor ke semua anggota pada baris itu." + (instansi ? " Skor berlatar hijau dimuat dari Google Form." : "") }) : null,
        h("div", { class: "table-wrap kk-wrap" }, h("table", { class: "kk-matrix" },
          h("thead", null, h("tr", null, h("th", { class: "kk-butir", scope: "col", text: instansi ? "Aspek penilaian instansi (CPMK)" : "Capaian pembelajaran (CPMK)" }), thMhs)),
          h("tbody", null, barisButir),
          h("tfoot", null, kakiNilai, kakiKontrib))),
        h("p", { class: "muted small", style: { marginTop: "6px" }, text: "* nilai sementara (belum semua CPMK terisi)." }),
        tabelIns,
        panelLogbook(kel.id),
        h("div", { class: "scorebar" },
          h("span", { class: "total" }, "Skor terisi:", terisiEl),
          h("div", { class: "actions" }, btnCetak, bisaUbah ? btnDraf : null, bisaUbah ? btnKirim : null)));
      hitung();
    }

    /* ================================================================ LOGBOOK (formulir dosen pembimbing) */
    /** Logbook mingguan dari Hub Pendaftaran KP untuk kelompok ini (hanya bila kelompok berasal dari pendaftaran mahasiswa). */
    function panelLogbook(kelompokId) {
      const box = h("div");
      (async () => {
        let r;
        try { r = await q(SP().rpc("kp_logbook_kelompok", { p_kelompok: kelompokId })); } catch (_) { return; }
        if (!r) return;
        const tglJam = (iso) => iso ? new Date(iso).toLocaleString("id-ID", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) : "—";
        const render = (log) => {
          const belum = log.filter((l) => !l.diperiksa_at).length;
          isiUlang(box, h("div", { class: "card", style: { marginTop: "16px" } },
            h("div", { class: "split" }, h("h2", { style: { margin: 0 }, text: "Logbook mingguan mahasiswa" }),
              h("span", { class: "badge " + (belum ? "warn" : "ok"), text: belum ? `${belum} belum diperiksa` : "Semua sudah diperiksa" })),
            h("p", { class: "muted small", style: { margin: "6px 0 12px" }, text: "Diisi mahasiswa dari halaman Pendaftaran KP. Tandai “Sudah diperiksa” (boleh dengan catatan); entri yang sudah diperiksa tidak dapat diubah mahasiswa." }),
            log.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
              h("thead", null, h("tr", null, ["Minggu", "Mahasiswa", "Kegiatan", "Pemeriksaan"].map((t) => h("th", { text: t })))),
              h("tbody", null, log.map((l) => h("tr", null,
                h("td", { class: "nowrap" }, h("b", { text: `Ke-${l.minggu_ke}` }), l.tanggal ? h("div", { class: "muted small", text: tgl(l.tanggal) }) : null),
                h("td", { class: "small" }, h("div", { text: l.nama }), h("div", { class: "muted", text: l.nim || "" })),
                h("td", { class: "small", style: { whiteSpace: "pre-wrap", minWidth: "240px" } }, l.kegiatan,
                  l.link && httpOk(l.link) ? h("div", null, h("a", { href: l.link, target: "_blank", rel: "noopener noreferrer", text: "Dokumentasi ↗" })) : null),
                h("td", { class: "small" }, l.diperiksa_at
                  ? [h("span", { class: "badge ok", text: "Diperiksa" }), h("div", { class: "muted", text: `${l.diperiksa_oleh || ""} · ${tglJam(l.diperiksa_at)}` }),
                     l.catatan_dosen ? h("div", { style: { whiteSpace: "pre-wrap" }, text: l.catatan_dosen }) : null,
                     h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Batalkan", on: { click: (e) => periksa(l, false, e.currentTarget) } })]
                  : h("button", { class: "btn btn-sm btn-primary", type: "button", text: "Sudah diperiksa", "aria-label": `Periksa logbook minggu ke-${l.minggu_ke} ${l.nama}`,
                      on: { click: (e) => periksa(l, true, e.currentTarget) } }))))))) : h("p", { class: "muted", text: "Belum ada entri logbook." })));
        };
        async function periksa(l, ya, tombol) {
          let catatan = null;
          if (ya) {
            catatan = await dialog({ title: `Logbook minggu ke-${l.minggu_ke} · ${l.nama}`, body: l.kegiatan.slice(0, 300), ok: "Tandai diperiksa",
              input: { label: "Catatan untuk mahasiswa (opsional)", placeholder: "mis. lengkapi dokumentasi pengukuran" } });
            if (catatan === false) return;
          }
          tombol.disabled = true;
          try { render(await q(SP().rpc("kp_logbook_periksa", { p_id: l.id, p_catatan: catatan || null, p_periksa: ya }))); toast(ya ? "Logbook ditandai diperiksa." : "Tanda diperiksa dibatalkan.", "ok"); }
          catch (e) { toast(pesanError(e), "bad"); tombol.disabled = false; }
        }
        render(r.logbook || []);
      })();
      return box;
    }

    /* ================================================================ PENDAFTARAN (Hub mahasiswa) — DRAF superadmin */
    const TITIK_KP = { radius: 8, color: "#fff", weight: 2, fillColor: "#2563eb", fillOpacity: 1 };   // tanpa berkas gambar penanda
    const VENDOR_KP = (p) => new URL("js/vendor/" + p, document.baseURI).href;
    let janjiLeafletKP = null;
    function muatLeafletKP() {
      if (window.L) return Promise.resolve(window.L);
      return (janjiLeafletKP ||= new Promise((resolve, reject) => {
        document.head.append(h("link", { rel: "stylesheet", href: VENDOR_KP("leaflet-1.9.4/leaflet.css") }));
        const sc = h("script", { src: VENDOR_KP("leaflet-1.9.4/leaflet.js") });
        sc.onload = () => resolve(window.L);
        sc.onerror = () => { janjiLeafletKP = null; reject(new Error("Pustaka peta gagal dimuat.")); };
        document.head.append(sc);
      }));
    }
    const ST_DAFTAR = {
      draf: ["Draf", "dim"], diajukan: ["Menunggu persetujuan", "warn"], revisi: ["Perlu revisi", "bad"], disetujui: ["Disetujui", "ok"],
      berangkat: ["Berangkat", "ok"], selesai: ["Selesai", "ok"], ditolak: ["Ditolak", "dim"],
    };
    const badgeDaftar = (s) => h("span", { class: "badge " + (ST_DAFTAR[s] || ["", "dim"])[1], text: (ST_DAFTAR[s] || [s])[0] });

    /** Tab "Pendaftaran (draf)": pengajuan KP dari mahasiswa, persetujuan & penetapan pembimbing, beban dosen, peta, ekspor CSV format Google Form. */
    async function panelPendaftaran(periodeList, aktif, muatUlang) {
      const [daftar, beban] = await Promise.all([q(SP().rpc("kp_daftar_admin_list")), q(SP().rpc("kp_daftar_beban"))]);
      const fa = stK("daftar", { status: "aktif", cari: "" });
      const hitung = (st) => daftar.filter((d) => d.status === st).length;
      const anggotaOk = (d) => d.anggota.filter((a) => ["diterima", "minta_keluar"].includes(a.status));
      const fStatus = h("select", { class: "input", style: { width: "auto" }, "aria-label": "Saring status pendaftaran" },
        [["aktif", "Semua yang berjalan"], ["diajukan", "Menunggu persetujuan"], ["revisi", "Perlu revisi"], ["draf", "Draf (belum diajukan)"],
         ["disetujui", "Disetujui"], ["berangkat", "Berangkat"], ["selesai", "Selesai"], ["ditolak", "Ditolak"], ["semua", "Semua"]]
          .map(([v, l]) => h("option", { value: v, text: l, selected: fa.status === v })));
      const fCari = h("input", { class: "input", type: "search", placeholder: "Cari nama/NIM/instansi…", value: fa.cari, style: { maxWidth: "280px" }, "aria-label": "Cari pendaftaran" });
      const tbody = h("tbody");
      const info = h("span", { class: "muted small" });
      function saring() {
        fa.status = fStatus.value; fa.cari = fCari.value;
        const c = fCari.value.trim().toLowerCase();
        const baris = daftar.filter((d) => (fa.status === "semua" ? true : fa.status === "aktif" ? !["selesai", "ditolak"].includes(d.status) : d.status === fa.status)
          && (!c || [d.instansi, d.ketua.nama, d.ketua.nim, ...d.anggota.map((a) => `${a.nama} ${a.nim}`)].join(" ").toLowerCase().includes(c)));
        info.textContent = `${baris.length} dari ${daftar.length} pengajuan`;
        isiUlang(tbody, baris.length ? baris.map((d) => h("tr", { class: "kph-baris" },
          h("td", null, badgeDaftar(d.status), d.kelompok_no ? h("span", { class: "kph-sub", text: `Kel. ${d.kelompok_no} · ${d.periode ? d.periode.kode : ""}` }) : null),
          h("td", { class: "small" }, d.anggota.map((a) => h("div", { style: a.status === "ditolak" ? { opacity: ".55", textDecoration: "line-through" } : null },
            `${a.nama}${a.ketua ? " (ketua)" : ""}`, h("span", { class: "kph-sub", text: `${a.nim || ""}${a.status !== "diterima" ? " · " + a.status.replace("_", " ") : ""}` })))),
          h("td", { class: "small" }, h("div", { text: d.instansi || "—" }), d.alamat_instansi ? h("span", { class: "kph-sub", text: d.alamat_instansi }) : null,
            d.tanggal_mulai ? h("span", { class: "kph-sub", text: `${tgl(d.tanggal_mulai)} – ${tgl(d.tanggal_selesai)}` }) : null),
          h("td", { class: "small" }, d.pembimbing ? h("div", null, h("b", { text: d.pembimbing.kode || "" }), " " + d.pembimbing.nama) : null,
            d.calon_pembimbing && (!d.pembimbing || d.pembimbing.id !== d.calon_pembimbing.id) ? h("span", { class: "kph-sub", text: `Calon: ${d.calon_pembimbing.kode || ""} ${d.calon_pembimbing.nama}` }) : null,
            !d.pembimbing && !d.calon_pembimbing ? "—" : null),
          h("td", { class: "small" }, d.link_proposal && httpOk(d.link_proposal) ? h("a", { href: d.link_proposal, target: "_blank", rel: "noopener noreferrer", text: "Proposal ↗" }) : "—",
            d.jumlah_logbook ? h("span", { class: "kph-sub", text: `Logbook ${d.jumlah_logbook} (${d.logbook_belum_diperiksa} belum diperiksa)` }) : null),
          h("td", { class: "nowrap" }, h("button", { class: "btn btn-sm " + (d.status === "diajukan" ? "btn-primary" : "btn-outline"), type: "button",
            text: d.status === "diajukan" ? "Periksa" : "Rincian", "aria-label": `${d.status === "diajukan" ? "Periksa" : "Rincian"} pengajuan ${d.ketua.nama}`,
            on: { click: () => periksaDaftar(d) } })))) : [h("tr", null, h("td", { colspan: 6, class: "muted", text: "Tidak ada pengajuan." }))]);
      }
      fStatus.addEventListener("change", saring);
      fCari.addEventListener("input", saring);
      saring();

      function eksporGform() {
        const rows = daftar.filter((d) => !["ditolak", "draf"].includes(d.status)).map((d) => {
          const ang = anggotaOk(d);
          const mhs = [0, 1, 2, 3].flatMap((i) => i === 0 ? [ang[0] ? ang[0].nama : "", ang[0] ? ang[0].nim : "", ang[0] ? ang[0].email || "" : "", ""]
            : [ang[i] ? ang[i].nama : "", ang[i] ? ang[i].nim : ""]);
          return [d.diajukan_at ? new Date(d.diajukan_at).toLocaleString("id-ID") : "", ...mhs, d.instansi || "", d.alamat_instansi || "", d.kontak_instansi || "", "",
            d.judul || "", (d.pembimbing || d.calon_pembimbing || {}).nama || "", d.tanggal_mulai || "", d.tanggal_selesai || "", "", d.link_surat || "", d.link_proposal || "", ""];
        });
        unduhCsv("Pendaftaran KP (format Google Form).csv",
          ["Timestamp", "NAMA MHS 1", "NIM 1", "EMAIL", "NO HP", "NAMA MHS 2", "NIM 2", "NAMA MHS 3", "NIM 3", "NAMA MHS 4", "NIM 4", "INSTANSI TUJUAN",
           "ALAMAT INSTANSI", "NO TELP INSTANSI/CONTACT PERSON", "PERIODE KRS KP (*contoh : Genap 2019/2020)", "JUDUL/TEMA KP", "CALON DOSEN PEMBIMBING",
           "TANGGAL MULAI", "TANGGAL SELESAI", "KRS", "Surat Kesediaan Membimbing dari Calon Dosen Pembimbing", "Proposal KP (diketahui pembimbing KP dan Kaprodi)",
           "Permohonan Penerbitan Ijin KP (diketahui pembimbing KP dan Kaprodi)"], rows);
      }

      async function periksaDaftar(d) {
        const dlg = $("#dialog");
        const bisaPutus = d.status === "diajukan";
        const bebanBy = Object.fromEntries(beban.map((b) => [b.orang_id, b]));
        const fPemb = h("select", { class: "input", "aria-label": "Dosen pembimbing yang ditetapkan", disabled: !bisaPutus },
          beban.slice().sort((a, b) => (a.kode || a.nama).localeCompare(b.kode || b.nama)).map((b) =>
            h("option", { value: b.orang_id, selected: b.orang_id === ((d.pembimbing || d.calon_pembimbing || {}).id),
              text: `${b.kode ? b.kode + " · " : ""}${b.nama} — ${b.kelompok_aktif} kelompok aktif${b.pengajuan_menunggu ? `, ${b.pengajuan_menunggu} pengajuan` : ""}${d.calon_pembimbing && b.orang_id === d.calon_pembimbing.id ? " (calon)" : ""}` })));
        const bukaPer = periodeList.filter((p) => !p.dikunci);
        const fPer = h("select", { class: "input", "aria-label": "Periode penilaian KP", disabled: !bisaPutus },
          bukaPer.length ? bukaPer.map((p) => h("option", { value: p.id, selected: aktif && p.id === aktif.id, text: p.nama })) : h("option", { value: "", text: "— belum ada periode terbuka —" }));
        const fCat = h("textarea", { class: "input", rows: 2, maxlength: 1000, placeholder: "Catatan untuk mahasiswa (wajib untuk revisi/tolak)", "aria-label": "Catatan verifikator", disabled: !bisaPutus });
        const calon = d.calon_pembimbing ? bebanBy[d.calon_pembimbing.id] : null;
        async function putuskan(aksi, tombol) {
          if (["revisi", "tolak"].includes(aksi) && !fCat.value.trim()) { fCat.focus(); return toast("Isi catatan/alasan untuk mahasiswa.", "bad"); }
          if (aksi === "setujui" && !fPer.value) return toast("Buat periode KP terbuka dulu.", "bad");
          tombol.disabled = true;
          try {
            const r = await q(SP().rpc("kp_daftar_putuskan", { p_daftar: d.id, p_aksi: aksi,
              p_data: aksi === "setujui" ? { pembimbing_id: fPemb.value, periode_id: fPer.value, catatan: fCat.value.trim() } : { catatan: fCat.value.trim() } }));
            dlg.close();
            toast(aksi === "setujui" ? `Disetujui → kelompok ${r.kelompok_no} ${r.periode ? r.periode.kode : ""} (pembimbing ${r.pembimbing ? r.pembimbing.kode || r.pembimbing.nama : "—"}).`
              : aksi === "revisi" ? "Dikembalikan ke mahasiswa untuk revisi." : "Pengajuan ditolak.", "ok");
            (r.peringatan || []).forEach((w) => toast(w.pesan));
            muatUlang();
          } catch (e) { toast(pesanError(e), "bad"); tombol.disabled = false; }
        }
        const link = (u, t) => u && httpOk(u) ? h("a", { href: u, target: "_blank", rel: "noopener noreferrer", text: t + " ↗" }) : h("span", { class: "muted", text: "—" });
        const peta = d.lat != null ? h("div", { class: "kph-peta", "aria-label": "Lokasi instansi" }) : null;
        isiUlang(dlg,
          h("div", { class: "dlg-body" },
            h("h2", { text: `Pengajuan KP · ${d.ketua.nama}` }),
            h("p", null, badgeDaftar(d.status), " ", h("span", { class: "muted small", text: d.diajukan_at ? `Diajukan ${new Date(d.diajukan_at).toLocaleString("id-ID")}` : "Belum diajukan" })),
            h("dl", { class: "kv" },
              h("dt", { text: "Anggota" }), h("dd", null, d.anggota.map((a) => h("div", null, `${a.nama} (${a.nim || "—"})${a.ketua ? " · ketua" : ""}`,
                a.status !== "diterima" ? h("span", { class: "badge dim kk-mini", text: a.status.replace("_", " ") }) : null))),
              h("dt", { text: "Instansi" }), h("dd", null, h("div", { text: d.instansi || "—" }),
                d.alamat_instansi ? h("div", { class: "muted small", text: d.alamat_instansi }) : null,
                d.kontak_instansi ? h("div", { class: "muted small", text: "Kontak: " + d.kontak_instansi }) : null),
              h("dt", { text: "Pelaksanaan" }), h("dd", { text: d.tanggal_mulai ? `${tgl(d.tanggal_mulai)} – ${tgl(d.tanggal_selesai)}` : "—" }),
              h("dt", { text: "Judul / tema" }), h("dd", { text: d.judul || "—" }),
              h("dt", { text: "Calon pembimbing" }), h("dd", { text: d.calon_pembimbing ? `${d.calon_pembimbing.kode || ""} ${d.calon_pembimbing.nama}${calon ? ` — beban: ${calon.kelompok_aktif} kelompok aktif, ${calon.pengajuan_menunggu} pengajuan` : ""}` : "—" }),
              h("dt", { text: "Tautan" }), h("dd", null, link(d.link_proposal, "Proposal"), " · ", link(d.link_surat, "Surat instansi"),
                d.link_laporan ? [" · ", link(d.link_laporan, "Laporan")] : null, d.link_poster ? [" · ", link(d.link_poster, "Poster")] : null),
              d.catatan_admin ? [h("dt", { text: "Catatan" }), h("dd", { style: { whiteSpace: "pre-wrap" }, text: d.catatan_admin })] : null,
              d.kelompok_no ? [h("dt", { text: "Penilaian" }), h("dd", { text: `Kelompok ${d.kelompok_no} · ${d.periode ? d.periode.nama : ""}` })] : null),
            peta,
            bisaPutus ? h("div", { class: "form-grid", style: { marginTop: "14px" } },
              h("div", { class: "field span-all" }, h("label", { text: "Dosen pembimbing (setujui calon atau arahkan ke dosen lain)" }), fPemb),
              h("div", { class: "field span-all" }, h("label", { text: "Masuk ke periode penilaian" }), fPer),
              h("div", { class: "field span-all" }, h("label", { text: "Catatan untuk mahasiswa" }), fCat)) : null),
          h("div", { class: "dlg-foot", style: { flexWrap: "wrap" } },
            h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => dlg.close() } }),
            bisaPutus ? [
              h("button", { class: "btn btn-ghost", type: "button", text: "Tolak", on: { click: (e) => putuskan("tolak", e.currentTarget) } }),
              h("button", { class: "btn btn-outline", type: "button", text: "Minta revisi", on: { click: (e) => putuskan("revisi", e.currentTarget) } }),
              h("button", { class: "btn btn-primary", type: "button", text: "Setujui & masukkan ke penilaian", on: { click: (e) => putuskan("setujui", e.currentTarget) } })] : null));
        dlg.classList.add("wide");
        dlg.addEventListener("close", () => dlg.classList.remove("wide"), { once: true });
        dlg.oncancel = null;
        dlg.showModal();
        if (peta) muatLeafletKP().then((L) => {
          const m = L.map(peta, { scrollWheelZoom: false }).setView([d.lat, d.lng], 13);
          L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", { maxZoom: 19, attribution: "© OpenStreetMap" }).addTo(m);
          L.circleMarker([d.lat, d.lng], TITIK_KP).addTo(m);
        }).catch(() => {});
      }

      const petaSebaran = h("div", { class: "kph-peta kph-peta-besar", "aria-label": "Peta sebaran lokasi KP" });
      const bertitik = daftar.filter((d) => d.lat != null && !["ditolak"].includes(d.status));
      if (bertitik.length) setTimeout(() => muatLeafletKP().then((L) => {
        if (!petaSebaran.isConnected) return;
        const m = L.map(petaSebaran, { scrollWheelZoom: false });
        L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", { maxZoom: 19, attribution: "© OpenStreetMap" }).addTo(m);
        const titik = bertitik.map((d) => L.circleMarker([d.lat, d.lng], TITIK_KP).addTo(m)
          .bindPopup(`<b>${(d.instansi || "").replace(/[<>&"]/g, "")}</b><br>${d.anggota.filter((a) => a.status === "diterima").map((a) => a.nama.replace(/[<>&"]/g, "")).join(", ")}`).getLatLng());
        m.fitBounds(L.latLngBounds(titik).pad(0.3), { maxZoom: 12 });
      }).catch(() => {}), 0);

      return h("div", null,
        h("div", { class: "notice info" }, h("span", null, h("b", { text: "Draf — hanya tampil untuk superadmin. " }),
          "Pengajuan dari tab Kerja Praktik di Hub Mahasiswa (", h("a", { href: "hub.html#/kp", text: "sipintas/hub.html" }),
          "). Saat disetujui, kelompok langsung dibuat di periode penilaian yang dipilih; lokasi & tanggal ikut berubah sampai mahasiswa menekan “Siap berangkat”. Mahasiswa uji coba diberi akses aplikasi “kpdaftar” di Pengguna & Akses.")),
        h("div", { class: "stats" },
          [["diajukan", "Menunggu persetujuan"], ["revisi", "Perlu revisi"], ["draf", "Draf"], ["disetujui", "Disetujui"], ["berangkat", "Berangkat"], ["selesai", "Selesai"]]
            .map(([k, l]) => h("button", { class: "stat", type: "button", on: { click: () => { fStatus.value = k; saring(); } } }, h("b", { text: hitung(k) }), h("span", { text: l })))),
        h("div", { class: "card" },
          h("div", { class: "split", style: { flexWrap: "wrap", gap: "8px", marginBottom: "10px" } },
            h("div", { class: "actions" }, fStatus, fCari, info),
            h("div", { class: "actions" }, h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Unduh CSV (format Google Form)", on: { click: eksporGform } }),
              h("button", { class: "btn btn-sm btn-ghost", type: "button", text: "Muat ulang", on: { click: muatUlang } }))),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Status", "Anggota", "Instansi & pelaksanaan", "Dosen pembimbing", "Tautan & logbook", ""].map((t) => h("th", { text: t })))), tbody))),
        h("div", { class: "card" }, h("h2", { text: "Beban bimbingan KP per dosen" }),
          h("p", { class: "muted small", style: { margin: "-6px 0 10px" }, text: "Kelompok aktif = kelompok KP di periode yang belum dikunci (termasuk dari impor CSV/Google Form). Pengajuan = calon pembimbing pada pengajuan yang menunggu/revisi." }),
          h("div", { class: "table-wrap", style: { maxHeight: "320px" } }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Dosen", "Kelompok aktif", "Pengajuan menunggu"].map((t) => h("th", { text: t })))),
            h("tbody", null, beban.filter((b) => b.kelompok_aktif || b.pengajuan_menunggu).map((b) =>
              h("tr", null, h("td", { text: `${b.kode ? b.kode + " · " : ""}${b.nama}` }), h("td", { class: "num", text: b.kelompok_aktif }), h("td", { class: "num", text: b.pengajuan_menunggu }))))))),
        bertitik.length ? h("div", { class: "card" }, h("h2", { text: `Peta sebaran lokasi KP (${bertitik.length})` }), petaSebaran) : null);
    }

    /* ================================================================ REKAP */
    async function viewRekap() {
      const { isPantau, lvl } = F();
      if (!isPantau) return halamanError("Tidak diizinkan", "Rekap nilai hanya untuk admin dan pemantau KP.");
      memuat();
      const periode = await daftarPeriode();
      const aktif = periodeAktif(periode);
      if (!aktif) return halamanError("Belum ada periode", "Belum ada periode Kerja Praktik.");
      const komp = await komponenPeriode(aktif.id);
      const [rekap, butir] = await Promise.all([
        q(SP().rpc("kp_rekap", { p_periode_id: aktif.id })),   // RPC: periode disaring di awal → cepat walau data bertahun-tahun
        butirKomponen(komp),
      ]);
      const fr = stK("rekap:" + aktif.id, { tab: "nilai", cari: "", kel: "", pemb: "", lengkap: "", urut: "kelompok", page: 1, size: 50 });
      const data = rekap;
      const huruf = {};
      data.forEach((r) => { if (r.huruf) huruf[r.huruf] = (huruf[r.huruf] || 0) + 1; });
      const nilaiK = (r, k) => (r.komponen && r.komponen[k.kode]) || {};

      const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
      function saring() {
        const c = fr.cari.toLowerCase();
        const rows = data.filter((r) => (!c || [r.nama, r.nim, r.instansi, r.judul_realisasi, r.pembimbing_nama, "kelompok " + r.kelompok_no].some((x) => String(x || "").toLowerCase().includes(c)))
          && (!fr.kel || String(r.kelompok_no) === fr.kel)
          && (!fr.pemb || r.pembimbing_kode === fr.pemb)
          && (!fr.lengkap || (fr.lengkap === "ya" ? r.nilai_akhir !== null : r.nilai_akhir === null)));
        if (fr.urut === "nama") rows.sort((a, b) => String(a.nama).localeCompare(String(b.nama), "id"));
        else if (fr.urut === "nilai") rows.sort((a, b) => (b.nilai_akhir ?? -1) - (a.nilai_akhir ?? -1));
        else if (fr.urut === "tanggal") rows.sort((a, b) => String(b.tanggal_penilaian || "").localeCompare(String(a.tanggal_penilaian || "")));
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
          h("td", { class: "small kp-inst-cell", title: r.instansi || "", text: r.instansi || "—" }),
          h("td", { class: "nowrap", title: r.pembimbing_nama || "", text: r.pembimbing_kode || "—" }),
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
        const pen = await q(SP().from("v_kp_penilaian").select("id,komponen_kode,status,tanggal").eq("kelompok_id", r.kelompok_id)).catch(() => []);
        const pIns = pen.find((p) => p.komponen_kode === "instansi");
        const pDsn = pen.find((p) => p.komponen_kode === "pembimbing");   // tanggal dosen pembimbing memberi nilai (untuk honorarium)
        const ins = pIns ? (await q(SP().from("kp_penilai_instansi").select("nama,email,tanggal,link_bukti,respon_id").eq("penilaian_id", pIns.id).eq("mahasiswa_id", r.mahasiswa_id)).catch(() => []))[0] : null;
        body.append(
          h("p", { class: "muted", text: `${r.nim} · ${r.instansi || "instansi —"}` }),
          h("dl", { class: "kv" },
            h("dt", { text: "Dosen pembimbing" }), h("dd", { text: r.pembimbing_nama || "—" }),
            h("dt", { text: "Pelaksanaan" }), h("dd", { text: rentang(r) }),
            h("dt", { text: "Judul realisasi" }), h("dd", { text: r.judul_realisasi || "—" }),
            h("dt", { text: "Pembimbing instansi" }), h("dd", null, ins && ins.nama ? h("span", { text: ins.nama + (ins.respon_id ? " (Google Form)" : "") }) : "—",
              ins && httpOk(ins.link_bukti) ? [" · ", h("a", { href: ins.link_bukti, target: "_blank", rel: "noopener noreferrer", text: "bukti" })] : null),
            h("dt", { text: "Tanggal penilaian" }), h("dd", null, pDsn && pDsn.tanggal ? tgl(pDsn.tanggal) : "—",
              pDsn && pDsn.tanggal && pDsn.status !== "final" ? h("span", { class: "muted small", text: " (draf, belum dikirim)" }) : null),
            r.keterangan ? [h("dt", { text: "Keterangan" }), h("dd", { text: r.keterangan })] : null),
          h("div", { class: "table-wrap", style: { marginTop: "10px" } }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Komponen", "Bobot", "Nilai", "Kontribusi", "Status", ""].map((t) => h("th", { text: t })))),
            h("tbody", null, komp.map((k) => {
              const x = nilaiK(r, k), p = pen.find((y) => y.komponen_kode === k.kode) || {};
              return h("tr", null, h("td", { text: k.peran_penilai || k.nama }), h("td", { class: "num", text: Number(k.bobot) + "%" }),
                h("td", { class: "num", text: x.terisi ? f2(x.nilai) + (x.terisi < x.jumlah_butir ? "*" : "") : "—" }),
                h("td", { class: "num", text: x.terisi === x.jumlah_butir ? f2(x.kontribusi) : "—" }),
                h("td", null, p.status ? badgeStatus(p.status) : "—"),
                h("td", null, p.id ? h("a", { class: "small", href: KR(`/nilai/${p.id}`), text: "Buka", on: { click: () => $("#dialog").close() } }) : null));
            })),
            h("tfoot", null, h("tr", null, h("th", { colspan: 3, text: "Nilai akhir" }), h("th", { class: "num", text: f2(r.nilai_akhir) }),
              h("th", { colspan: 2 }, r.huruf ? h("span", { class: "badge ok", text: r.huruf }) : "—"))))),
          ...(r.status !== "aktif" ? [h("p", { class: "muted small", text: "Mahasiswa berstatus mundur — tidak mendapat nilai akhir." })] : []));
      }
      function csv() {
        const rows = saring();
        unduhCsv(`Rekap Nilai KP ${aktif.kode.replace("/", "-")} ${tglLokal()}.csv`,
          ["Kelompok", "NIM", "Nama", "Status", "Instansi", "Dosen Pembimbing", "Tanggal Mulai", "Tanggal Selesai", "Judul Realisasi",
            ...komp.map((k) => `${k.peran_penilai || k.nama} (${Number(k.bobot)}%)`), "Nilai Akhir", "Huruf", "Tanggal Penilaian"],
          rows.map((r) => [r.kelompok_no, r.nim, r.nama, r.status, r.instansi, r.pembimbing_nama, r.tanggal_mulai, r.tanggal_selesai, r.judul_realisasi,
            ...komp.map((k) => { const x = nilaiK(r, k); return x.terisi ? Number(x.nilai).toFixed(2) : ""; }),
            r.nilai_akhir ?? "", r.huruf ?? "", r.tanggal_penilaian ?? ""]));
      }
      const reset = () => { fr.page = 1; isiTabel(); };
      const kelOpsi = [...new Set(data.map((r) => r.kelompok_no))].sort((a, b) => a - b);
      const pembOpsi = [...new Map(data.filter((r) => r.pembimbing_kode).map((r) => [r.pembimbing_kode, r.pembimbing_nama])).entries()].sort();
      const isiNilai = h("div", null,
        h("div", { class: "stats" },
          h("div", { class: "stat" }, h("b", { text: data.length }), h("span", { text: "Mahasiswa" })),
          h("div", { class: "stat" }, h("b", { text: data.filter((r) => r.nilai_akhir !== null).length }), h("span", { text: "Nilai akhir lengkap" })),
          h("div", { class: "stat warn" }, h("b", { text: data.filter((r) => r.nilai_akhir === null && r.status === "aktif").length }), h("span", { text: "Belum lengkap" })),
          Object.entries(huruf).sort().map(([k, n]) => h("div", { class: "stat" }, h("b", { text: n }), h("span", { text: "Huruf " + k })))),
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", placeholder: "Cari nama, NIM, instansi, judul, dosen…", value: fr.cari, on: { input: (e) => { fr.cari = e.target.value; reset(); } } }),
          h("select", { class: "input", "aria-label": "Kelompok", on: { change: (e) => { fr.kel = e.target.value; reset(); } } }, h("option", { value: "", text: "Semua kelompok" }),
            kelOpsi.map((k) => h("option", { value: String(k), text: "Kelompok " + k, selected: fr.kel === String(k) }))),
          h("select", { class: "input", "aria-label": "Dosen pembimbing", on: { change: (e) => { fr.pemb = e.target.value; reset(); } } }, h("option", { value: "", text: "Semua pembimbing" }),
            pembOpsi.map(([k, n]) => h("option", { value: k, text: `${k} · ${n}`, selected: fr.pemb === k }))),
          h("select", { class: "input", "aria-label": "Kelengkapan", on: { change: (e) => { fr.lengkap = e.target.value; reset(); } } },
            [["", "Semua nilai"], ["ya", "Nilai lengkap"], ["tidak", "Belum lengkap"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.lengkap === k }))),
          h("select", { class: "input", "aria-label": "Urutkan", on: { change: (e) => { fr.urut = e.target.value; reset(); } } },
            [["kelompok", "Urut: Kelompok"], ["tanggal", "Urut: Penilaian terbaru"], ["nama", "Urut: Nama A–Z"], ["nilai", "Urut: Nilai tertinggi"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.urut === k }))),
          info),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, h("th", { text: "#" }), h("th", { class: "num", text: "Kel" }), h("th", { text: "NIM" }), h("th", { text: "Nama" }),
            h("th", { text: "Instansi" }), h("th", { text: "Pemb." }),
            komp.map((k) => h("th", { class: "num", title: k.peran_penilai || k.nama, text: `${singkat(k)} ${Number(k.bobot)}%` })),
            h("th", { class: "num", text: "Nilai Akhir" }), h("th", { text: "Huruf" }))),
          tbody)),
        pagerBox,
        h("p", { class: "muted small", style: { marginTop: "8px" }, text: "Nilai akhir = 60% Dosen Pembimbing + 40% Pembimbing Instansi, muncul bila keduanya lengkap. Angka abu-abu = penilaian belum final; huruf kuning = ada komponen yang belum final." }));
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
          if (k === "progres") isiUlang(isiProgres, await matriksProgres(aktif, komp, false));
          if (k === "cpmk") isiUlang(isiCpmk, await panelCpmk(aktif, komp, butir, data));
        } catch (e) { isiUlang(panel[k], h("div", { class: "notice bad", text: pesanError(e) })); }
      }
      const tabs = h("div", { class: "tabs", role: "tablist" },
        [["nilai", "Rekap nilai"], ["progres", "Progres penilaian"], ["cpmk", "Capaian CPMK"]].map(([k, l]) =>
          h("button", { type: "button", role: "tab", dataset: { k }, on: { click: () => bukaTab(k) } }, l)));
      tampil(
        kepala("Kerja Praktik · Rekapitulasi", "Rekap Nilai Kerja Praktik", lvl === "pemantau" ? "Mode pemantau: hanya melihat. Klik baris untuk rincian." : "Klik baris untuk rincian per komponen.",
          h("div", { class: "actions" }, pilihPeriode(periode, aktif, viewRekap), h("button", { class: "btn btn-outline", type: "button", text: "Unduh CSV", on: { click: csv } }))),
        tabs, isiNilai, isiProgres, isiCpmk);
      isiTabel();
      bukaTab(fr.tab);
    }

    /** Capaian per CPMK (per komponen) → ringkasan + unduhan untuk SIPORTO. */
    async function panelCpmk(periode, komp, butir, rekap) {
      const pi = await q(SP().from("v_kp_pi").select("mahasiswa_id,komponen_kode,butir_no,skor").eq("periode_id", periode.id));
      const per = {}, byMhs = {};
      pi.forEach((x) => {
        const k = x.komponen_kode + "|" + x.butir_no;
        (per[k] ||= []).push(Number(x.skor));
        (byMhs[x.mahasiswa_id] ||= {})[k] = x.skor;
      });
      const rata = (a) => a.length ? a.reduce((s, v) => s + v, 0) / a.length : null;
      const kolom = komp.flatMap((k) => butir.filter((b) => b.komponen_id === k.id).map((b) => ({ k, b, key: k.kode + "|" + b.no })));
      function unduh() {
        unduhCsv(`Capaian CPMK KP ${periode.kode.replace("/", "-")}.csv`,
          ["Kelompok", "NIM", "Nama", ...kolom.map(({ k, b }) => `${singkat(k)} ${b.clo || "CPMK-" + b.no} (${b.pi || ""})`)],
          rekap.filter((r) => r.status === "aktif").sort((a, b) => a.kelompok_no - b.kelompok_no || String(a.nama).localeCompare(String(b.nama), "id"))
            .map((r) => [r.kelompok_no, r.nim, r.nama, ...kolom.map(({ key }) => { const v = (byMhs[r.mahasiswa_id] || {})[key]; return v == null ? "" : Number(v).toFixed(2); })]));
      }
      return h("div", null,
        h("p", { class: "muted", style: { marginBottom: "12px" }, text: "Skor per CPMK langsung dari penilai komponen itu; tabel menampilkan rerata seluruh mahasiswa aktif yang sudah dinilai." }),
        komp.map((k) => h("div", { class: "card" }, h("h2", { text: `${k.peran_penilai || k.nama} · ${Number(k.bobot)}%` }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["CPMK", k.kode === "instansi" ? "SO" : "PI", "Capaian yang dinilai", "Rerata", "Terendah", "< 60", "Mahasiswa"].map((t, i) => h("th", { class: i >= 3 ? "num" : "", text: t })))),
            h("tbody", null, butir.filter((b) => b.komponen_id === k.id).map((b) => {
              const v = per[k.kode + "|" + b.no] || [];
              return h("tr", null, h("td", { class: "nowrap", text: b.clo || "CPMK-" + b.no }), h("td", { class: "small", text: b.pi || "—" }),
                h("td", null, h("div", { text: b.uraian })),
                h("td", { class: "num" }, h("b", { text: v.length ? f2(rata(v)) : "—" })), h("td", { class: "num", text: v.length ? f2(Math.min(...v)) : "—" }),
                h("td", { class: "num", text: v.filter((x) => x < 60).length }), h("td", { class: "num", text: v.length }));
            })))))),
        h("div", { class: "actions", style: { marginTop: "12px" } },
          h("button", { class: "btn btn-outline", type: "button", text: "Unduh capaian per mahasiswa (CSV)", on: { click: unduh } })));
    }

    /** Matriks kelompok × komponen (status). admin=true → kelompok & sel bisa diklik untuk mengelola. */
    async function matriksProgres(periode, komp, admin, onUbah) {
      const [kel, ang] = await Promise.all([
        q(SP().from("v_kp_kelompok").select("*").eq("periode_id", periode.id).order("no")),
        q(SP().from("v_kp_anggota").select("kelompok_id,mahasiswa_id,nim,nama,status,urutan,keterangan").eq("periode_id", periode.id).order("urutan")),
      ]);
      const fs = stK("progres:" + periode.id + (admin ? ":a" : ""), { cari: "", saring: "", page: 1, size: 20 });
      const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
      const angBy = {};
      ang.forEach((a) => { (angBy[a.kelompok_id] ||= []).push(a); });
      const penOf = (k, kode) => (k.penilaian || []).find((p) => p.komponen === kode);
      const semua = kel.flatMap((k) => k.penilaian || []);
      const n = (st) => semua.filter((p) => p.status === st).length;
      function sel(k, kp) {
        const p = penOf(k, kp.kode);
        const isi = p ? [badgeStatus(p.status), p.terisi && p.status !== "final" ? h("small", { class: "muted", text: `${p.terisi}/${p.perlu}` }) : null,
          p.tanggal ? h("small", { class: "muted", text: tgl(p.tanggal) }) : null] : [h("span", { class: "badge dim", text: "—" })];
        if (!admin || !p) return h("td", { class: "kk-sel" }, isi);
        return h("td", { class: "kk-sel" }, h("button", { type: "button", class: "kk-selbtn", title: `Kelola ${kp.peran_penilai || kp.nama} kelompok ${k.no}`,
          on: { click: () => kelolaPenilaian(periode, k, kp, p, onUbah) } }, isi));
      }
      function isiTabel() {
        const c = fs.cari.toLowerCase();
        const rows = kel.filter((k) => {
          const a = angBy[k.id] || [];
          return (!c || ["kelompok " + k.no, k.instansi, k.judul_usulan, k.judul_realisasi, k.pembimbing_nama, k.pembimbing_kode, ...a.map((x) => x.nama), ...a.map((x) => x.nim)]
            .some((x) => String(x || "").toLowerCase().includes(c)))
            && (!fs.saring || (fs.saring === "belum" ? (k.penilaian || []).some((p) => p.status !== "final")
              : fs.saring === "pembimbing" ? !k.pembimbing_id
                : fs.saring === "form" ? k.jumlah_respon_form < k.jumlah_anggota
                  : !k.instansi || !k.tanggal_mulai));
        });
        info.textContent = `${rows.length} dari ${kel.length} kelompok`;
        isiUlang(tbody, ...potong(rows, fs).map((k) => {
          const a = angBy[k.id] || [];
          return h("tr", null,
            h("td", { class: "prgg-kelcell" }, admin ? h("button", { type: "button", class: "kk-kel", on: { click: () => kelolaKelompok(periode, k, a, onUbah) } }, h("b", { text: "Kel " + k.no }))
              : h("b", { text: "Kel " + k.no }),
              h("div", { class: "prgg-judul small", title: k.instansi || "", text: k.instansi || "— instansi belum diisi —" }),
              h("div", { class: "muted small", text: rentang(k) })),
            h("td", { class: "small" }, k.pembimbing_id ? h("span", { class: "kk-kode", title: k.pembimbing_nama || "", text: k.pembimbing_kode || k.pembimbing_nama })
              : h("span", { class: "badge bad", text: "Belum ada" })),
            h("td", { class: "small" }, h("details", null, h("summary", { text: `${a.filter((x) => x.status === "aktif").length} mahasiswa` }),
              h("ol", { class: "kk-anggota" }, a.map((x) => h("li", { class: x.status === "mundur" ? "mundur" : "" }, h("span", { text: x.nama }), h("small", { text: x.nim })))))),
            komp.map((kp) => sel(k, kp)),
            h("td", { class: "num small", title: "Mahasiswa yang sudah punya respons Google Form instansi", text: `${k.jumlah_respon_form}/${k.jumlah_anggota}` }));
        }));
        isiUlang(pagerBox, pager(rows.length, fs, isiTabel, [10, 20, 50]));
      }
      const wrap = h("div", null,
        h("div", { class: "stats" },
          h("div", { class: "stat" }, h("b", { text: kel.length }), h("span", { text: "Kelompok" })),
          h("div", { class: "stat" }, h("b", { text: ang.filter((a) => a.status === "aktif").length }), h("span", { text: "Mahasiswa aktif" })),
          h("div", { class: "stat" }, h("b", { text: `${n("final")}/${semua.length}` }), h("span", { text: "Penilaian final" })),
          h("div", { class: "stat warn" }, h("b", { text: n("draf") }), h("span", { text: "Draf" })),
          h("div", { class: "stat warn" }, h("b", { text: kel.filter((k) => !k.pembimbing_id).length }), h("span", { text: "Tanpa pembimbing" }))),
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", placeholder: "Cari kelompok, instansi, mahasiswa, dosen…", value: fs.cari, on: { input: (e) => { fs.cari = e.target.value; fs.page = 1; isiTabel(); } } }),
          h("select", { class: "input", "aria-label": "Saring kelompok", on: { change: (e) => { fs.saring = e.target.value; fs.page = 1; isiTabel(); } } },
            [["", "Semua kelompok"], ["belum", "Ada penilaian belum final"], ["pembimbing", "Belum ada pembimbing"], ["form", "Respons form belum lengkap"], ["data", "Instansi/tanggal belum diisi"]]
              .map(([k, v]) => h("option", { value: k, text: v, selected: fs.saring === k }))),
          info),
        kel.length ? h("div", { class: "table-wrap" }, h("table", { class: "data kk-progres" },
          h("thead", null, h("tr", null, h("th", { text: "Kelompok & instansi" }), h("th", { text: "Pembimbing" }), h("th", { text: "Anggota" }),
            komp.map((k) => h("th", { title: k.peran_penilai || k.nama, text: `${singkat(k)} · ${Number(k.bobot)}%` })), h("th", { class: "num", text: "Form" }))),
          tbody)) : h("div", { class: "empty", text: admin ? "Belum ada kelompok. Unggah daftar kelompok lewat tab “Upload kelompok (CSV)”." : "Belum ada kelompok pada periode ini." }),
        kel.length ? pagerBox : null);
      if (kel.length) isiTabel();
      return wrap;
    }

    /* ================================================================ ADMIN */
    async function viewAdmin() {
      const { isAdmin, lvl } = F();
      if (!isAdmin) return halamanError("Tidak diizinkan", "Halaman ini khusus admin KP.");
      memuat();
      const periode = await daftarPeriode(true);
      const aktif = periodeAktif(periode);
      const fa = stK("admin", { tab: "kelompok" });
      const muatUlang = () => viewAdmin();
      if (!aktif) {
        return tampil(kepala("Kerja Praktik · Admin", "Kelola Kerja Praktik", "Belum ada periode."),
          h("button", { class: "btn btn-primary", type: "button", text: "+ Periode baru", on: { click: () => periodeBaru(null) } }));
      }
      const komp = await komponenPeriode(aktif.id);
      const panel = { kelompok: h("div"), upload: h("div"), pembimbing: h("div"), respon: h("div"), email: h("div"), komponen: h("div") };
      const label = { kelompok: "Kelompok & progres", upload: "Upload kelompok (CSV)", pembimbing: "Atur pembimbing", respon: "Respons Google Form", email: "Email penilaian", komponen: "Komponen & rubrik" };
      // DRAF Hub Pendaftaran KP (8 Des 2026): hanya superadmin (verifikator sementara); server juga menolak selain superadmin
      const verifDaftar = !!(F().me && F().me.superadmin);
      if (verifDaftar) { panel.pendaftaran = h("div"); label.pendaftaran = "Pendaftaran (draf)"; }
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
          if (k === "upload") isiUlang(panel[k], panelUpload(aktif, () => { state.admin.tab = "pembimbing"; muatUlang(); }));
          if (k === "pembimbing") isiUlang(panel[k], await panelPembimbing(aktif, muatUlang));
          if (k === "respon") isiUlang(panel[k], await panelRespon(aktif, komp));
          if (k === "email") isiUlang(panel[k], await panelEmail());
          if (k === "komponen") isiUlang(panel[k], await panelKomponen(aktif, komp));
          if (k === "pendaftaran") isiUlang(panel[k], await panelPendaftaran(periode, aktif, () => { dimuat.pendaftaran = false; dimuat.kelompok = false; buka("pendaftaran"); }));
        } catch (e) { isiUlang(panel[k], h("div", { class: "notice bad", text: pesanError(e) })); }
      }
      const tabs = h("div", { class: "tabs", role: "tablist" }, Object.entries(label).map(([k, l]) =>
        h("button", { type: "button", role: "tab", dataset: { k }, on: { click: () => buka(k) } }, l)));
      const tutupSemua = komp.every((k) => !k.dibuka);
      const total = Number(komp.reduce((a, k) => a + Number(k.bobot), 0).toFixed(3));
      tampil(
        kepala("Kerja Praktik · Admin", "Kelola Kerja Praktik",
          lvl === "superadmin" ? "Anda membuka mode admin sebagai superadmin (akses penuh)." : "Kelompok, dosen pembimbing, data KP, unggah CSV, dan respons Google Form — tanpa menyentuh spreadsheet.",
          h("div", { class: "actions" }, pilihPeriode(periode, aktif, viewAdmin),
            h("button", { class: "btn btn-outline", type: "button", text: "+ Periode baru", on: { click: () => periodeBaru(aktif) } }),
            aktif.dikunci ? h("button", { class: "btn btn-danger", type: "button", text: "Buka kunci periode", on: { click: () => kunciPeriode(aktif, false) } })
              : h("button", { class: "btn btn-outline", type: "button", text: "Kunci periode", on: { click: () => kunciPeriode(aktif, true) } }),
            aktif.dikunci ? null : h("button", { class: "btn btn-danger", type: "button", text: "Hapus periode", on: { click: () => hapusPeriode(aktif) } }))),
        h("div", { class: "card kk-periode" },
          h("dl", { class: "kv" },
            h("dt", { text: "Periode" }), h("dd", null, aktif.nama, " ", h("span", { class: "badge " + (aktif.dikunci ? "dim" : aktif.status === "berjalan" ? "ok" : ""), text: aktif.dikunci ? "Dikunci" : STATUS_PERIODE[aktif.status] })),
            h("dt", { text: "Tanggal" }), h("dd", { text: aktif.tanggal_mulai || aktif.tanggal_selesai ? `${tgl(aktif.tanggal_mulai)} – ${tgl(aktif.tanggal_selesai)}` : "—" }),
            h("dt", { text: "Komponen & bobot" }), h("dd", { text: komp.map((k) => `${k.peran_penilai || k.nama} ${Number(k.bobot)}%`).join(" · ") + (total !== 100 ? `  (total ${total}% — periksa!)` : "") }),
            h("dt", { text: "Google Form instansi" }), h("dd", null, aktif.link_form_instansi
              ? h("a", { href: aktif.link_form_instansi, target: "_blank", rel: "noopener noreferrer", text: aktif.link_form_instansi }) : h("span", { class: "muted", text: "— belum diisi —" }))),
          h("div", { class: "actions", style: { marginTop: "12px" } },
            h("button", { class: "btn btn-sm btn-outline", type: "button", text: "Ubah keterangan periode", on: { click: () => ubahPeriode(aktif) } }))),
        aktif.dikunci ? h("div", { class: "notice info", text: "Periode dikunci: semua data dan nilai beku. Buka kunci (dengan alasan) bila perlu koreksi." }) : null,
        !aktif.dikunci && tutupSemua ? h("div", { class: "notice warn", text: "Semua komponen masih tertutup: kartu penilaian belum tampil bagi dosen. Buka di tab “Komponen & rubrik”." }) : null,
        aktif.catatan ? h("div", { class: "notice warn", style: { whiteSpace: "pre-wrap" }, text: aktif.catatan }) : null,
        tabs, Object.values(panel));
      buka(panel[fa.tab] ? fa.tab : "kelompok");
    }

    async function periodeBaru(dari) {
      const fKode = h("input", { class: "input", placeholder: "2027/2028" });
      const fNama = h("input", { class: "input", placeholder: "Kerja Praktik 2027/2028" });
      const fMulai = h("input", { class: "input", type: "date" }), fSelesai = h("input", { class: "input", type: "date" });
      const fForm = h("input", { class: "input", type: "url", placeholder: "https://forms.gle/…" });
      fKode.addEventListener("input", () => { if (!fNama.dataset.ubah) fNama.value = fKode.value ? "Kerja Praktik " + fKode.value : ""; });
      fNama.addEventListener("input", () => { fNama.dataset.ubah = "1"; });
      const ok = await formDialog("Periode Kerja Praktik baru",
        dari ? `Komponen, bobot, dan rubrik disalin dari ${dari.nama}. Semua komponen dimulai tertutup.` : "Komponen & rubrik disalin dari periode terbaru.",
        [["Kode tahun ajaran", fKode], ["Nama periode", fNama], ["Tanggal mulai", fMulai], ["Tanggal selesai", fSelesai], ["Tautan Google Form instansi (opsional)", fForm, true]], "Buat periode",
        () => {
          if (!/^\d{4}\/\d{4}( [A-Za-z0-9-]+)?$/.test(fKode.value.trim()) || !fNama.value.trim()) { toast("Isi kode (mis. 2027/2028) dan nama.", "bad"); return false; }
          if (fForm.value.trim() && !/^https:\/\//i.test(fForm.value.trim())) { toast("Tautan form harus diawali https://", "bad"); return false; }
          return true;
        });
      if (!ok) return;
      try {
        const id = await q(SP().rpc("kp_buat_periode", { p_kode: fKode.value.trim(), p_nama: fNama.value.trim(), p_salin_dari: dari ? dari.id : null,
          p_semester: null, p_tanggal_mulai: fMulai.value || null, p_tanggal_selesai: fSelesai.value || null, p_link_form: fForm.value.trim() || null }));
        simpanPeriode(id); toast("Periode dibuat.", "ok"); state.admin = { tab: "upload" }; viewAdmin();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function ubahPeriode(p) {
      const fNama = h("input", { class: "input", value: p.nama });
      const fStatus = h("select", { class: "input" }, Object.entries(STATUS_PERIODE).map(([k, v]) => h("option", { value: k, text: v, selected: p.status === k })));
      const fMulai = h("input", { class: "input", type: "date", value: p.tanggal_mulai || "" }), fSelesai = h("input", { class: "input", type: "date", value: p.tanggal_selesai || "" });
      const fForm = h("input", { class: "input", type: "url", value: p.link_form_instansi || "", placeholder: "https://forms.gle/…" });
      const ok = await formDialog("Keterangan periode", null, [["Nama", fNama], ["Status", fStatus], ["Tanggal mulai", fMulai], ["Tanggal selesai", fSelesai],
        ["Tautan Google Form instansi", fForm, true]], "Simpan",
        () => (!fForm.value.trim() || /^https:\/\//i.test(fForm.value.trim())) ? true : (toast("Tautan form harus diawali https://", "bad"), false));
      if (!ok) return;
      try {
        await q(SP().from("kp_periode").update({ nama: fNama.value.trim() || p.nama, status: fStatus.value,
          tanggal_mulai: fMulai.value || null, tanggal_selesai: fSelesai.value || null, link_form_instansi: fForm.value.trim() || null }).eq("id", p.id));
        toast("Periode diperbarui.", "ok"); viewAdmin();
      } catch (e) { toast(pesanError(e), "bad"); }
    }
    async function kunciPeriode(p, kunci) {
      if (kunci) {
        const pen = await q(SP().from("v_kp_penilaian").select("status").eq("periode_id", p.id));
        const belum = pen.filter((x) => x.status !== "final").length;
        const ok = await dialog({ title: "Kunci periode?", ok: "Kunci periode",
          body: `${belum ? `Masih ada ${belum} penilaian yang belum final. ` : ""}Setelah dikunci, kelompok dan nilai ${p.nama} tidak dapat diubah.` });
        if (!ok) return;
      }
      const alasan = kunci ? null : await dialog({ title: "Buka kunci periode?", body: `Data ${p.nama} akan dapat diubah lagi.`, ok: "Buka kunci", danger: true,
        input: { label: "Alasan (wajib, tercatat)", required: true } });
      if (!kunci && !alasan) return;
      try { await q(SP().rpc("kp_kunci_periode", { p_periode_id: p.id, p_kunci: kunci, p_alasan: alasan })); toast(kunci ? "Periode dikunci." : "Kunci periode dibuka.", "ok"); viewAdmin(); }
      catch (e) { toast(pesanError(e), "bad"); }
    }

    /** Hapus periode beserta seluruh kelompok & nilainya (konfirmasi: ketik kode periode). */
    async function hapusPeriode(p) {
      let info = { kel: 0, ang: 0, final: 0 };
      try {
        const [kel, ang, pen] = await Promise.all([
          q(SP().from("kp_kelompok").select("id").eq("periode_id", p.id)),
          q(SP().from("kp_anggota").select("mahasiswa_id").eq("periode_id", p.id)),
          q(SP().from("v_kp_penilaian").select("status").eq("periode_id", p.id)),
        ]);
        info = { kel: kel.length, ang: ang.length, final: pen.filter((x) => x.status !== "belum").length };
      } catch (_) { /* tetap tampilkan dialog */ }
      const fKode = h("input", { class: "input", placeholder: p.kode, autocomplete: "off", "aria-label": "Ketik kode periode" });
      const ok = await formDialog(`Hapus ${p.nama}?`,
        `Periode ini beserta ${info.kel} kelompok, ${info.ang} anggota, dan ${info.final} penilaian yang sudah berisi nilai akan dihapus permanen. ` +
        "Data mahasiswa dan respons Google Form tidak ikut terhapus. Tindakan ini tercatat di log audit dan tidak dapat dibatalkan.",
        [[`Ketik “${p.kode}” untuk mengonfirmasi`, fKode, true]], "Hapus periode",
        () => fKode.value.trim() === p.kode ? true : (toast(`Ketik kode periode “${p.kode}” persis.`, "bad"), false), false, true);
      if (!ok) return;
      try {
        const r = await q(SP().rpc("kp_hapus_periode", { p_periode_id: p.id, p_konfirmasi: fKode.value.trim() }));
        try { sessionStorage.removeItem("sipintas.kp.periode"); } catch (_) { /* abaikan */ }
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

    async function kelolaPenilaian(periode, kel, kp, p, onUbah) {
      const kunci = periode.dikunci;
      const fTgl = h("input", { class: "input", type: "date", value: p.tanggal || "", disabled: kunci || p.status === "final" });
      const dlg = $("#dialog");
      const tutup = () => dlg.close();
      const detail = (await q(SP().from("v_kp_penilaian").select("catatan,sumber,dikirim_at").eq("id", p.penilaian_id)))[0] || {};
      async function simpan() {
        try { await q(SP().from("kp_penilaian").update({ tanggal: fTgl.value || null }).eq("id", p.penilaian_id)); tutup(); toast("Tanggal disimpan.", "ok"); onUbah && onUbah(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      async function bukaKunci() {
        tutup();
        const alasan = await dialog({ title: "Buka kunci nilai?", body: `${kp.peran_penilai || kp.nama} Kelompok ${kel.no}`, ok: "Buka kunci", danger: true, input: { label: "Alasan (wajib, tercatat)", required: true } });
        if (!alasan) return;
        try { await q(SP().rpc("kp_buka_kunci", { p_penilaian_id: p.penilaian_id, p_alasan: alasan })); toast("Kunci dibuka.", "ok"); onUbah && onUbah(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      isiUlang(dlg,
        h("div", { class: "dlg-body" }, h("h2", { text: `${kp.peran_penilai || kp.nama} · Kelompok ${kel.no}` }),
          h("p", { class: "muted small", text: `${kel.instansi || "instansi —"} · Pembimbing: ${kel.pembimbing_nama || "belum ada"}` }),
          h("p", null, badgeStatus(p.status), " ", h("span", { class: "muted small", text: `${p.terisi}/${p.perlu} skor terisi` + (detail.sumber && detail.sumber !== "sipintas" ? ` · sumber: ${detail.sumber}` : "") })),
          h("div", { class: "form-grid" }, h("div", { class: "field" }, h("label", { text: "Tanggal penilaian" }), fTgl)),
          p.status === "final" ? h("p", { class: "muted small", text: "Nilai sudah final; buka kunci dulu bila perlu koreksi." }) : null,
          detail.catatan ? h("div", { class: "note-box small", style: { whiteSpace: "pre-wrap" }, text: detail.catatan }) : null),
        h("div", { class: "dlg-foot", style: { flexWrap: "wrap" } },
          h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: tutup } }),
          p.status === "final" && !kunci ? h("button", { class: "btn btn-outline", type: "button", text: "Buka kunci", on: { click: bukaKunci } }) : null,
          h("a", { class: "btn btn-outline", href: KR(`/nilai/${p.penilaian_id}`), text: p.status === "final" || kunci ? "Lihat nilai" : "Isi nilai (admin)", on: { click: tutup } }),
          !kunci && p.status !== "final" ? h("button", { class: "btn btn-primary", type: "button", text: "Simpan", on: { click: simpan } }) : null));
      dlg.oncancel = null;
      dlg.showModal();
    }

    /**
     * Dialog kelompok (admin): data KP (pembimbing, instansi, tanggal, judul, tautan, catatan) disimpan dengan tombol,
     * anggota dikelola langsung lewat RPC kp_kelola_anggota (tambah, ubah, pindah, tukar, keluarkan) — tanpa unggah ulang CSV.
     */
    async function kelolaKelompok(periode, kel, anggotaAwal, onUbah) {
      const dlg = $("#dialog");
      const off = periode.dikunci;
      const dosen = await api.dosenList();
      const adaFinal = (kel.penilaian || []).some((p) => p.status === "final");
      let berubah = false;
      const fPemb = h("select", { class: "input", disabled: off || adaFinal, "aria-label": "Dosen pembimbing" },
        h("option", { value: "", text: "— pilih dosen pembimbing —" }),
        dosen.filter((d) => d.status !== "Nonaktif" || d.orang_id === kel.pembimbing_id)
          .map((d) => h("option", { value: d.orang_id, text: `${d.kode_dosen || "—"} · ${d.nama_gelar}`, selected: d.orang_id === kel.pembimbing_id })));
      const fInst = h("input", { class: "input", value: kel.instansi || "", disabled: off, maxlength: 300 });
      const fAlamat = h("input", { class: "input", value: kel.alamat_instansi || "", disabled: off, maxlength: 500 });
      const fKontak = h("input", { class: "input", value: kel.kontak_instansi || "", disabled: off, maxlength: 300, placeholder: "nama & no. telp contact person" });
      const fMulai = h("input", { class: "input", type: "date", value: kel.tanggal_mulai || "", disabled: off });
      const fSelesai = h("input", { class: "input", type: "date", value: kel.tanggal_selesai || "", disabled: off });
      const fUsul = h("textarea", { class: "input", rows: 2, value: kel.judul_usulan || "", disabled: off, maxlength: 500 });
      const fReal = h("textarea", { class: "input", rows: 2, value: kel.judul_realisasi || "", disabled: off, maxlength: 500 });
      const fLink = Object.fromEntries(TAUTAN.map(([kol]) => [kol, h("input", { class: "input", type: "url", placeholder: "https://…", value: kel[kol] || "", disabled: off })]));
      const fCat = h("textarea", { class: "input", rows: 2, value: kel.catatan || "", disabled: off });
      const awal = () => ({ p: kel.pembimbing_id || "", i: kel.instansi || "", a: kel.alamat_instansi || "", k: kel.kontak_instansi || "", m: kel.tanggal_mulai || "", s: kel.tanggal_selesai || "",
        u: kel.judul_usulan || "", r: kel.judul_realisasi || "", c: kel.catatan || "", ...Object.fromEntries(TAUTAN.map(([kol]) => [kol, kel[kol] || ""])) });
      const kini = () => ({ p: fPemb.value, i: fInst.value.trim(), a: fAlamat.value.trim(), k: fKontak.value.trim(), m: fMulai.value, s: fSelesai.value,
        u: fUsul.value.trim(), r: fReal.value.trim(), c: fCat.value.trim(), ...Object.fromEntries(TAUTAN.map(([kol]) => [kol, fLink[kol].value.trim()])) });
      let dasar = awal();
      const ubahData = () => { const x = kini(); return Object.keys(x).some((k) => x[k] !== dasar[k]); };

      async function simpan(e) {
        const salah = TAUTAN.find(([kol]) => fLink[kol].value.trim() && !httpOk(fLink[kol].value));
        if (salah) return toast(`Tautan ${salah[1]} harus diawali http:// atau https://`, "bad");
        if (fMulai.value && fSelesai.value && fSelesai.value < fMulai.value) return toast("Tanggal selesai tidak boleh sebelum tanggal mulai.", "bad");
        const btn = e && e.currentTarget; if (btn) btn.disabled = true;
        try {
          if ((fPemb.value || null) !== (kel.pembimbing_id || null)) {
            const r = await q(SP().rpc("kp_atur_pembimbing", { p_periode_id: periode.id, p_data: [{ kelompok_id: kel.id, pembimbing_id: fPemb.value || null }] }));
            if ((r.galat || []).length) throw new Error(r.galat.map((g) => g.pesan).join(" "));
            kel.pembimbing_id = fPemb.value || null;
          }
          const data = { instansi: fInst.value.trim(), alamat_instansi: fAlamat.value.trim(), kontak_instansi: fKontak.value.trim(),
            tanggal_mulai: fMulai.value, tanggal_selesai: fSelesai.value,
            judul_usulan: fUsul.value.trim(), judul_realisasi: fReal.value.trim(), catatan: fCat.value.trim() };
          TAUTAN.forEach(([kol]) => { data[kol] = fLink[kol].value.trim(); });
          await q(SP().rpc("kp_simpan_kelompok", { p_kelompok_id: kel.id, p_data: data }));
          Object.assign(kel, data); dasar = awal(); berubah = true;
          tutupPaksa = false; btnTutup.textContent = "Tutup";
          toast(`Data KP kelompok ${kel.no} diperbarui.`, "ok");
        } catch (err) { toast(pesanError(err), "bad"); }
        if (btn) btn.disabled = false;
      }

      /* ---------- anggota: setiap aksi langsung tersimpan lewat RPC kp_kelola_anggota ---------- */
      let anggota = anggotaAwal || [], lain = [];
      const tbody = h("tbody"), pesanBox = h("div");
      async function muatAnggota() {
        const semua = await q(SP().from("v_kp_anggota").select("kelompok_id,kelompok_no,mahasiswa_id,nim,nama,email,status,urutan,keterangan,data_kp,ada_nilai")
          .eq("periode_id", periode.id).order("kelompok_no").order("urutan"));
        anggota = semua.filter((a) => a.kelompok_id === kel.id);
        lain = semua.filter((a) => a.kelompok_id !== kel.id && !a.ada_nilai);
        isiAnggota();
      }
      async function aksi(nama, data, tombol) {
        if (tombol) tombol.disabled = true;
        try {
          const r = await q(SP().rpc("kp_kelola_anggota", { p_kelompok_id: kel.id, p_aksi: nama, p_data: data }));
          berubah = true;
          toast(r.pesan, "ok");
          isiUlang(pesanBox, (r.peringatan || []).length ? h("div", { class: "notice warn", text: r.peringatan.map((w) => w.pesan).join(" ") }) : null);
          if (nama !== "ubah") dibuka = null;
          await muatAnggota();
          return true;
        } catch (e) { toast(pesanError(e), "bad"); if (tombol) tombol.disabled = false; return false; }
      }
      function barisEdit(a) {
        const fKet = h("input", { class: "input", value: a.keterangan || "", placeholder: "mis. izin sakit 3 hari", maxlength: 300, "aria-label": "Keterangan " + a.nim });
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
        return h("tr", { class: "prgg-edit" }, h("td", { colspan: 5 },
          h("div", { class: "prgg-edit-isi" },
            h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Keterangan" }), h("div", { class: "prgg-edit-baris" }, fKet, simpanKet)),
            a.data_kp ? h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Data mahasiswa" }),
              h("div", { class: "prgg-edit-baris" }, fNama, fEmail, simpanData))
              : h("p", { class: "muted small", text: "Nama & email berasal dari data induk MyDTGD (diubah oleh superadmin). Untuk NIM yang salah: keluarkan, lalu tambahkan NIM yang benar." }),
            a.ada_nilai ? h("p", { class: "muted small", text: "Sudah punya nilai di kelompok ini — tidak bisa dipindah atau ditukar. Ubah status menjadi “mundur” bila perlu." })
              : [h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Pindah ke kelompok lain" }),
                  h("div", { class: "prgg-edit-baris" }, fKel, pindah, h("span", { class: "muted small", text: "Nomor yang belum ada akan dibuat sebagai kelompok baru." }))),
                h("div", { class: "prgg-edit-grup" }, h("b", { class: "small", text: "Tukar dengan mahasiswa kelompok lain" }),
                  h("div", { class: "prgg-edit-baris" }, fTukar, tukar))])));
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
            "aria-label": (dibuka === a.mahasiswa_id ? "Tutup " : "Ubah ") + a.nim,
            "aria-expanded": String(dibuka === a.mahasiswa_id), on: { click: () => { dibuka = dibuka === a.mahasiswa_id ? null : a.mahasiswa_id; isiAnggota(); } } });
          const baris = h("tr", { class: a.status === "mundur" ? "mundur" : "" },
            h("td", { class: "muted", text: i + 1 }), h("td", { class: "nowrap small", text: a.nim }),
            h("td", null, h("div", { text: a.nama }), a.email ? h("small", { class: "muted", text: a.email }) : null,
              a.keterangan ? h("small", { class: "muted", text: "Ket.: " + a.keterangan }) : null,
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

      let tutupPaksa = false;
      const btnTutup = h("button", { class: "btn btn-outline", type: "button", text: "Tutup", on: { click: () => {
        if (!off && ubahData() && !tutupPaksa) {
          tutupPaksa = true; btnTutup.textContent = "Tutup tanpa menyimpan";
          return toast("Data KP belum disimpan. Klik “Simpan data KP”, atau klik sekali lagi untuk menutup tanpa menyimpan.");
        }
        dlg.close();
      } } });
      dlg.classList.add("wide");
      dlg.addEventListener("close", () => { dlg.classList.remove("wide"); if (berubah && onUbah) onUbah(); }, { once: true });
      isiUlang(dlg,
        h("div", { class: "dlg-body" }, h("h2", { text: `Kelompok ${kel.no}` }),
          h("p", { class: "muted small", text: `${periode.nama}${off ? " · periode dikunci (hanya-baca)" : ""}` }),
          h("h3", { class: "prgg-sub", text: "Data KP" }),
          h("div", { class: "form-grid" },
            h("div", { class: "field span-all" }, h("label", { text: "Dosen pembimbing" }), fPemb,
              adaFinal ? h("small", { class: "muted", text: "Sudah ada nilai final; buka kunci nilai dulu untuk mengganti pembimbing." }) : null),
            h("div", { class: "field span-all" }, h("label", { text: "Instansi tempat KP" }), fInst),
            h("div", { class: "field span-all" }, h("label", { text: "Alamat instansi" }), fAlamat),
            h("div", { class: "field span-all" }, h("label", { text: "Kontak instansi / contact person" }), fKontak),
            h("div", { class: "field" }, h("label", { text: "Tanggal mulai" }), fMulai),
            h("div", { class: "field" }, h("label", { text: "Tanggal selesai" }), fSelesai),
            h("div", { class: "field span-all" }, h("label", { text: "Judul usulan" }), fUsul),
            h("div", { class: "field span-all" }, h("label", { text: "Judul realisasi" }), fReal),
            TAUTAN.map(([kol, l]) => h("div", { class: "field" }, h("label", { text: "Tautan " + l }), fLink[kol])),
            h("div", { class: "field span-all" }, h("label", { text: "Catatan admin" }), fCat)),
          off ? null : h("div", { class: "actions end", style: { marginTop: "10px" } },
            h("button", { class: "btn btn-primary btn-sm", type: "button", text: "Simpan data KP", on: { click: simpan } })),
          h("h3", { class: "prgg-sub", text: "Anggota" }),
          h("p", { class: "muted small", style: { margin: "0 0 8px" }, text: off ? "Periode dikunci." :
            "Perubahan anggota langsung tersimpan (tanpa unggah ulang CSV). Mahasiswa “mundur” tidak dinilai; yang sudah bernilai tidak bisa dipindah, ditukar, atau dikeluarkan." }),
          pesanBox,
          h("div", { class: "table-wrap" }, h("table", { class: "data prgg-anggota" },
            h("thead", null, h("tr", null, ["#", "NIM", "Nama", "Status", ""].map((t) => h("th", { text: t })))), tbody)),
          off ? null : h("div", { class: "prgg-tambah" }, h("b", { class: "small", text: "Tambah anggota" }),
            h("div", { class: "prgg-edit-baris" }, tNim, tNama, tEmail, tBtn),
            h("p", { class: "muted small", style: { margin: "4px 0 0" }, text: "Mahasiswa yang sudah terdaftar cukup NIM-nya. Bila ia anggota kelompok lain di periode ini (dan belum bernilai), ia dipindah ke kelompok ini. Respons Google Form instansi miliknya otomatis ditautkan." }))),
        h("div", { class: "dlg-foot" },
          off ? null : h("button", { class: "btn btn-danger", type: "button", style: { marginRight: "auto" }, text: "Hapus kelompok", on: { click: hapus } }),
          btnTutup));
      dlg.oncancel = (e) => { if (!off && ubahData() && !tutupPaksa) { e.preventDefault(); btnTutup.click(); } };
      isiAnggota();
      dlg.showModal();
      try { await muatAnggota(); } catch (e) { isiUlang(tbody, h("tr", null, h("td", { colspan: 5, class: "muted", text: pesanError(e) }))); }

      async function hapus() {
        const adaNilai = (kel.penilaian || []).some((p) => p.terisi > 0);
        berubah = false; dlg.close();
        const fKonf = h("input", { class: "input", placeholder: "HAPUS", autocomplete: "off", "aria-label": "Ketik HAPUS" });
        const ok = await formDialog(`Hapus Kelompok ${kel.no}?`,
          `Kelompok ${kel.no} (${anggota.length} anggota${kel.instansi ? ", " + kel.instansi : ""}) akan dihapus dari ${periode.nama}.` +
          (adaNilai ? " Kelompok ini SUDAH PUNYA NILAI — nilainya ikut terhapus permanen." : " Belum ada nilai yang tersimpan.") +
          " Data mahasiswa tetap ada; tindakan tercatat di log audit.",
          adaNilai ? [["Ketik “HAPUS” untuk mengonfirmasi", fKonf, true]] : [], "Hapus kelompok",
          () => !adaNilai || fKonf.value.trim() === "HAPUS" ? true : (toast("Ketik HAPUS (huruf kapital) untuk mengonfirmasi.", "bad"), false), false, true);
        if (!ok) { onUbah && onUbah(); return; }
        try {
          const r = await q(SP().rpc("kp_hapus_kelompok", { p_kelompok_id: kel.id, p_konfirmasi: adaNilai ? fKonf.value.trim() : null }));
          toast(`Kelompok ${r.kelompok} dihapus (${r.anggota} anggota${r.skor ? ", " + r.skor + " skor" : ""}).`, "ok");
        } catch (e) { toast(pesanError(e), "bad"); }
        onUbah && onUbah();
      }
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
    // Urutan alias = prioritas (mis. sheet lama punya "Pembimbing" = nama bergelar dan "Dosen Pembimbing" = kode → pakai kode)
    const ALIAS_KEL = {
      kelompok: ["kelompok", "kel", "nokelompok", "kelompokno", "group"], nim: ["nim", "nomorinduk"],
      nama: ["nama", "namamahasiswa", "mahasiswa"], email: ["email", "surel", "emailugm", "emailmahasiswa"],
      // opsional, per kelompok (cukup di salah satu baris kelompok)
      instansi: ["instansi", "instansitujuan", "instansikp", "namainstansi", "tempatkp", "instansitempatkp"],
      alamat_instansi: ["alamatinstansi", "alamat"],
      kontak_instansi: ["kontakinstansi", "contactperson", "notelpinstansicontactperson", "notelpinstansi", "kontak", "narahubung", "cp"],
      judul_usulan: ["judul", "judulkp", "judultemakp", "judultema", "temakp", "judulusulan"],
      pembimbing: ["pembimbing", "dosenpembimbing", "calondosenpembimbing", "kodedosen", "dosen"],
      tanggal_mulai: ["tanggalmulai", "tglmulai", "mulai"], tanggal_selesai: ["tanggalselesai", "tglselesai", "selesai"],
    };
    const OPSI_KEL = ["instansi", "alamat_instansi", "kontak_instansi", "judul_usulan", "pembimbing", "tanggal_mulai", "tanggal_selesai"];
    const ALIAS_RESPON = {
      waktu: ["timestamp", "waktu", "cap waktu", "capwaktu"], email: ["emailaddress", "email", "alamatemail"],
      nama: ["namamahasiswa", "nama"], nim: ["nim"], pelaksanaan: ["pelaksanaankerjapraktik", "pelaksanaan"],
      nama_penilai: ["namapembimbinginstansi", "namapenilai", "pembimbinginstansi"],
      judul_laporan: ["judullaporankerjapraktik", "judullaporan", "judul"],
      keterampilan_khusus: ["keterampilankhususkajian", "keterampilankhusus"], saran: ["saranuntukmahasiswa", "saran"],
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
        (res.kelompok || []).length ? h("div", { class: "card" }, h("h2", { text: `Pratinjau kelompok (${res.kelompok.length})` }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["Kel.", "Anggota", "Instansi", "Dosen pembimbing", "Pelaksanaan", "Judul / tema"].map((t) => h("th", { text: t })))),
            h("tbody", null, res.kelompok.slice(0, 300).map((k) => h("tr", null,
              h("td", { class: "nowrap" }, h("b", { text: k.no }), k.baru ? h("span", { class: "badge info kk-mini", text: k.otomatis ? "baru · otomatis" : "baru" }) : null),
              h("td", { class: "small" }, (k.anggota || []).map((a) => h("div", { text: a }))),
              h("td", { class: "small" }, h("div", { text: k.instansi || "—" }), k.kontak_instansi ? h("small", { class: "muted", text: k.kontak_instansi }) : null),
              h("td", { class: "small" }, String(k.pembimbing || "").startsWith("⚠")
                ? h("span", { class: "badge warn", title: "Tidak dikenali — atur di tab Atur pembimbing", text: k.pembimbing.replace(/^⚠\s*/, "") + " (tidak dikenali)" })
                : (k.pembimbing || "—")),
              h("td", { class: "small nowrap", text: k.tanggal_mulai || k.tanggal_selesai ? `${k.tanggal_mulai ? tgl(k.tanggal_mulai) : "?"} – ${k.tanggal_selesai ? tgl(k.tanggal_selesai) : "?"}` : "—" }),
              h("td", { class: "small", text: k.judul_usulan || "—" }))))))) : null,
        (res.peringatan || []).length ? h("div", { class: "card" }, h("h2", { text: `Catatan (${res.peringatan.length})` }),
          h("ul", { class: "kk-list" }, res.peringatan.slice(0, 300).map((g) => h("li", { text: (g.baris ? `Baris ${g.baris}: ` : "") + g.pesan })))) : null);
    }
    /** Kotak unggah CSV umum: file/tempel → siapkan(teks) → rpc(payload, simpan). */
    /** Membungkus <input type=file> menjadi zona pilih file yang rapi (sama dengan modul KK). */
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

    function kotakUnggah({ judul, placeholder, siapkan, kirim, ringkasan, opsiGanti, konfirmasi, onSimpan }) {
      const fFile = h("input", { class: "input", type: "file", accept: ".csv,.txt,text/csv", "aria-label": "File CSV" });
      const fTeks = h("textarea", { class: "input", rows: 6, "aria-label": "Isi CSV", placeholder });
      const fGanti = opsiGanti ? h("input", { type: "checkbox" }) : null;
      const hasil = h("div");
      let payload = null;
      const btnPeriksa = h("button", { class: "btn btn-outline", type: "button", text: "Periksa", on: { click: () => periksa(false) } });
      const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan ke database", disabled: true, on: { click: () => periksa(true) } });
      [fFile, fGanti].filter(Boolean).forEach((f) => f.addEventListener("change", () => { payload = null; btnSimpan.disabled = true; }));
      fTeks.addEventListener("input", () => { payload = null; btnSimpan.disabled = true; if (fTeks.value) fFile.value = ""; });
      fFile.addEventListener("change", () => { if (fFile.files.length) fTeks.value = ""; });
      async function periksa(simpan) {
        try {
          btnPeriksa.disabled = btnSimpan.disabled = true;
          if (!simpan || !payload) {
            const teks = fFile.files && fFile.files[0] ? await bacaFile(fFile) : fTeks.value;
            if (!teks.trim()) throw new Error("Pilih file CSV atau tempel isinya terlebih dahulu.");
            payload = siapkan(teks);
          }
          if (simpan) {
            const ok = await dialog({ title: "Simpan ke database?", ok: "Simpan", body: konfirmasi(fGanti && fGanti.checked) });
            if (!ok) { btnPeriksa.disabled = false; btnSimpan.disabled = false; return; }
          }
          const res = await kirim(payload, simpan, fGanti && fGanti.checked);
          isiUlang(hasil,
            payload.info ? h("div", { class: "notice info", text: payload.info }) : null,
            h("p", { class: "muted small", text: `Terbaca ${payload.data.length} baris · pemisah “${payload.sep === "\t" ? "tab" : payload.sep}” · kolom: ${payload.kolom.join(", ")}` +
              (payload.abaikan.length ? ` · diabaikan: ${payload.abaikan.join(", ")}` : "") }),
            laporanImpor(res, ringkasan));
          btnSimpan.disabled = !res.ok || res.disimpan;
          btnPeriksa.disabled = false;
          if (res.disimpan) { toast("Tersimpan ke database.", "ok"); payload = null; kosongkanFile(fFile); onSimpan && setTimeout(onSimpan, 1200); }
        } catch (e) { toast(pesanError(e), "bad"); btnPeriksa.disabled = false; }
      }
      return h("div", { class: "card" }, h("h2", { text: judul }),
        h("div", { class: "form-grid" },
          h("div", { class: "field span-all" }, zonaFile(fFile, { judul: "Pilih file CSV atau seret ke sini", hint: "CSV / TXT · maks. 2 MB" })),
          h("div", { class: "field span-all" }, h("label", { text: "…atau tempel isi CSV / salin dari Excel" }), fTeks),
          fGanti ? h("label", { class: "kk-check span-all" }, fGanti, " " + opsiGanti) : null),
        h("div", { class: "actions end", style: { marginTop: "12px" } }, btnPeriksa, btnSimpan),
        hasil);
    }

    function panelUpload(periode, onSimpan) {
      if (periode.dikunci) return h("div", { class: "notice info", text: "Periode dikunci; daftar kelompok tidak dapat diubah." });
      function siapkan(teks) {
        const { sep, rows } = uraiCsv(teks);
        if (rows.length < 2) throw new Error("File harus berisi baris judul dan minimal satu baris data.");
        // baris judul = baris pertama yang memuat "nim" atau "nim 1" (sheet lama bisa berjudul beberapa baris)
        const iJudul = rows.findIndex((r) => r.some((c) => /^nim\d?$/.test(kunciKolom(c))));
        if (iJudul < 0) throw new Error("Kolom wajib “nim” tidak ditemukan di baris judul.");
        const judul = rows[iJudul], kunci = judul.map(kunciKolom);
        const isi = (r, idx) => idx == null || idx < 0 ? "" : String(r[idx] ?? "").replace(/\s+/g, " ").trim();
        const nimKe = kunci.map((k, i) => [k.match(/^nim(\d)$/), i]).filter(([m]) => m).map(([m, i]) => [+m[1], i]).sort((x, y) => x[0] - y[0]);

        if (nimKe.length) {
          // Format pendaftaran (Google Form): 1 baris = 1 kelompok, NAMA MHS 1/NIM 1 … NAMA MHS n/NIM n, tanpa nomor kelompok
          const { peta } = petaKolom(judul, ALIAS_KEL);
          const dipakai = new Set(Object.values(peta).filter((i) => !["nim", "nama"].includes(Object.keys(peta).find((k) => peta[k] === i))));
          const anggotaKol = nimKe.map(([n, iNim]) => {
            const iNama = kunci.findIndex((k) => [`namamhs${n}`, `namamahasiswa${n}`, `nama${n}`, `mahasiswa${n}`].includes(k));
            const iEmail = kunci.findIndex((k) => [`email${n}`, `emailmhs${n}`, `emailmahasiswa${n}`].includes(k));
            [iNim, iNama, iEmail].filter((i) => i >= 0).forEach((i) => dipakai.add(i));
            return { iNim, iNama, iEmail: iEmail >= 0 ? iEmail : n === nimKe[0][0] ? peta.email : -1 };
          });
          const data = [];
          rows.slice(iJudul + 1).forEach((r, ri) => {
            const baris = iJudul + ri + 2;
            const anggota = anggotaKol.map((c) => ({ nim: isi(r, c.iNim), nama: isi(r, c.iNama), email: isi(r, c.iEmail) })).filter((x) => x.nim || x.nama);
            if (!anggota.length) return;
            const opsi = {};
            OPSI_KEL.forEach((k) => { if (k in peta) opsi[k] = isi(r, peta[k]); });
            const noKel = "kelompok" in peta ? isi(r, peta.kelompok) : "";
            anggota.forEach((x, j) => data.push({ baris, ...(noKel ? { kelompok: noKel } : { grup: String(baris) }), ...x, ...(j === 0 ? opsi : {}) }));
          });
          const kolom = ["nim 1–" + nimKe[nimKe.length - 1][0], ...Object.keys(peta).filter((k) => !["nim", "nama"].includes(k))];
          return { data, sep, kolom, abaikan: judul.filter((j, i) => j.trim() && !dipakai.has(i)).map((j) => j.trim()),
            info: `Format pendaftaran terdeteksi: satu baris = satu kelompok (maks. ${nimKe.length} mahasiswa)` +
              ("kelompok" in peta ? "." : "; nomor kelompok diberikan otomatis (anggota yang sudah berkelompok di periode ini tetap di kelompoknya).") };
        }

        const { peta, abaikan } = petaKolom(judul, ALIAS_KEL);
        if (!("kelompok" in peta)) throw new Error("Kolom “kelompok” tidak ditemukan. Untuk file tanpa nomor kelompok, pakai format pendaftaran: satu baris satu kelompok dengan kolom NAMA MHS 1, NIM 1, NAMA MHS 2, NIM 2, … (nomor kelompok otomatis).");
        const data = rows.slice(iJudul + 1).map((r, i) => {
          const o = { baris: iJudul + i + 2 };
          Object.entries(peta).forEach(([k, idx]) => { o[k] = isi(r, idx); });
          return o;
        }).filter((o) => o.nim || o.kelompok);
        return { data, sep, abaikan, kolom: Object.keys(peta) };
      }
      return h("div", null,
        h("div", { class: "card" }, h("h2", { text: "1. Siapkan file" }),
          h("p", null, "Dua format diterima (dikenali otomatis dari baris judul):"),
          h("ul", { class: "kk-list", style: { maxHeight: "none", margin: "8px 0" } },
            h("li", null, h("b", { text: "Daftar kelompok" }), " — satu baris per mahasiswa: ", h("code", { text: "kelompok, nim, nama, email" }), "."),
            h("li", null, h("b", { text: "Pendaftaran Google Form" }), " — satu baris per kelompok: ", h("code", { text: "NAMA MHS 1, NIM 1, EMAIL, NAMA MHS 2, NIM 2, …" }),
              ". Tanpa nomor kelompok: nomor diberikan otomatis; unggah ulang file yang sama tidak menggandakan kelompok.")),
          h("p", null, "Kolom opsional per kelompok (boleh tidak ada; yang kosong tidak menimpa data lama): ",
            h("code", { text: "instansi, alamat_instansi, kontak_instansi, judul, pembimbing, tanggal_mulai, tanggal_selesai" }),
            ". Judul kolom Google Form seperti “INSTANSI TUJUAN”, “NO TELP INSTANSI/CONTACT PERSON”, “JUDUL/TEMA KP”, “CALON DOSEN PEMBIMBING” juga dikenali."),
          h("ul", { class: "kk-list", style: { maxHeight: "none", margin: "8px 0" } },
            h("li", { text: "Pemisah boleh koma (,), titik koma (;), atau tab (salin langsung dari Excel/Google Sheets)." }),
            h("li", { text: "Wajib: nim (dan nomor kelompok untuk format daftar kelompok). Nama wajib bila NIM belum terdaftar; email boleh kosong (formulir pendaftaran hanya memuat email mahasiswa 1)." }),
            h("li", { text: "NIM yang mirip NIM terdaftar (kemungkinan salah ketik) ditolak sebelum disimpan." }),
            h("li", { text: "Dosen pembimbing boleh kode (DYN), email, atau nama bergelar seperti di formulir; yang tidak dikenali dilewati dengan catatan dan diatur di tab “Atur pembimbing”. Tanggal: 2026-10-05, 05/10/2026, atau 5 Oktober 2026." }),
            h("li", { text: "Data KP lain (judul realisasi, tautan dokumen, keterangan) diisi langsung di sistem oleh admin (klik kelompok di tab “Kelompok & progres”) atau oleh dosen pembimbing (tombol “Ubah data KP” di formulir penilaian)." }),
            h("li", { text: "Perubahan anggota berikutnya (tambah, ubah, pindah, tukar, keluarkan) cukup lewat klik kelompok di tab “Kelompok & progres” — tidak perlu mengunggah ulang CSV satu angkatan." })),
          h("div", { class: "actions", style: { marginTop: "10px" } },
            h("a", { class: "btn btn-outline btn-sm", href: "assets/template/kp_kelompok.csv", download: "template_kelompok_kp.csv", text: "Unduh template CSV" }),
            h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Unduh daftar saat ini (CSV)", on: { click: () => eksporKelompok(periode) } }))),
        kotakUnggah({
          judul: "2. Unggah & periksa",
          placeholder: "kelompok;nim;nama;email;instansi;pembimbing\n1;23/500001/TK/50001;Nama Mahasiswa Satu;;Badan Informasi Geospasial;DYN\n1;23/500002/TK/50002;Nama Mahasiswa Dua;mahasiswa.dua@mail.ugm.ac.id;;\n\n…atau tempel langsung baris dari spreadsheet pendaftaran (Timestamp, NAMA MHS 1, NIM 1, EMAIL, …)",
          siapkan,
          kirim: (p, simpan, ganti) => q(SP().rpc("kp_impor_kelompok", { p_periode_id: periode.id, p_baris: p.data, p_simpan: simpan, p_ganti: !!ganti })),
          ringkasan: [["baris", "Baris"], ["kelompok", "Kelompok"], ["kelompok_baru", "Kelompok baru"], ["mahasiswa_baru", "Mahasiswa baru"],
            ["data_kp", "Data KP terisi"], ["pembimbing", "Pembimbing terisi"],
            ["anggota_baru", "Anggota baru"], ["pindah", "Pindah kelompok"], ["dikeluarkan", "Dikeluarkan"], ["mundur", "Ditandai mundur"],
            ["respon_form_tercocok", "Respons form tercocok"]],
          opsiGanti: "Ganti seluruh daftar (mahasiswa yang tidak ada di file dikeluarkan)",
          konfirmasi: (ganti) => ganti ? "Mode GANTI: mahasiswa yang tidak ada di file akan dikeluarkan (atau ditandai mundur bila sudah punya nilai)."
            : "Kelompok dan anggota di file akan ditambahkan/diperbarui; atribut KP yang terisi di file (instansi, kontak, judul, pembimbing, tanggal) disimpan, yang kosong tidak menimpa data lama.",
          onSimpan,
        }));
    }
    async function eksporKelompok(periode) {
      try {
        const [ang, kel] = await Promise.all([
          q(SP().from("v_kp_anggota").select("kelompok_id,kelompok_no,nim,nama,email,status,urutan").eq("periode_id", periode.id).order("kelompok_no").order("urutan")),
          q(SP().from("v_kp_kelompok").select("id,instansi,alamat_instansi,kontak_instansi,judul_usulan,pembimbing_kode,pembimbing_email,tanggal_mulai,tanggal_selesai").eq("periode_id", periode.id)),
        ]);
        const kelBy = Object.fromEntries(kel.map((k) => [k.id, k]));
        const sudah = new Set();
        unduhCsv(`Kelompok KP ${periode.kode.replace("/", "-")}.csv`,
          ["kelompok", "nim", "nama", "email", "instansi", "alamat_instansi", "kontak_instansi", "judul", "pembimbing", "tanggal_mulai", "tanggal_selesai"],
          ang.filter((a) => a.status === "aktif").map((a) => {
            const k = kelBy[a.kelompok_id] || {}, pertama = !sudah.has(a.kelompok_id);
            sudah.add(a.kelompok_id);
            return [a.kelompok_no, a.nim, a.nama, a.email || "", ...(pertama ? [k.instansi, k.alamat_instansi, k.kontak_instansi, k.judul_usulan,
              k.pembimbing_kode || k.pembimbing_email, k.tanggal_mulai, k.tanggal_selesai].map((x) => x || "") : ["", "", "", "", "", "", ""])];
          }));
      } catch (e) { toast(pesanError(e), "bad"); }
    }

    /* ================================================================ ATUR PEMBIMBING (interaktif) */
    async function panelPembimbing(periode, onUbah) {
      const [kel, ang, dosen] = await Promise.all([
        q(SP().from("v_kp_kelompok").select("id,no,pembimbing_id,instansi,penilaian,jumlah_anggota").eq("periode_id", periode.id).order("no")),
        q(SP().from("v_kp_anggota").select("kelompok_id,nama,status,urutan").eq("periode_id", periode.id).order("urutan")),
        api.dosenList(),
      ]);
      if (!kel.length) return h("div", { class: "empty", text: "Belum ada kelompok. Unggah daftar kelompok lewat tab “Upload kelompok (CSV)”." });
      const aktifDosen = dosen.filter((d) => d.status !== "Nonaktif");
      const namaDosen = Object.fromEntries(dosen.map((d) => [d.orang_id, d]));
      const angBy = {};
      ang.filter((a) => a.status === "aktif").forEach((a) => { (angBy[a.kelompok_id] ||= []).push(a.nama); });
      const beku = periode.dikunci;
      const sel = {}, cek = {}, awal = {}, kunci = {};
      kel.forEach((k) => { awal[k.id] = k.pembimbing_id || ""; kunci[k.id] = (k.penilaian || []).some((p) => p.status === "final"); });
      const opsi = (pilih, kosong = "— belum ditentukan —") => [h("option", { value: "", text: kosong }),
        ...aktifDosen.concat(pilih && !aktifDosen.find((d) => d.orang_id === pilih) && namaDosen[pilih] ? [namaDosen[pilih]] : [])
          .map((d) => h("option", { value: d.orang_id, text: `${d.kode_dosen || "—"} · ${d.nama}`, selected: d.orang_id === pilih }))];
      const infoUbah = h("span", { class: "muted small" });
      const btnSimpan = h("button", { class: "btn btn-primary", type: "button", text: "Simpan perubahan", disabled: true, on: { click: simpan } });
      const btnBatal = h("button", { class: "btn btn-outline", type: "button", text: "Batalkan", disabled: true, on: { click: () => { dirty = false; onUbah && onUbah(); } } });
      const bebanBox = h("div");
      const perubahan = () => kel.filter((k) => sel[k.id].value !== awal[k.id]).map((k) => ({ kelompok_id: k.id, pembimbing_id: sel[k.id].value || null }));
      function segar() {
        const ub = perubahan();
        kel.forEach((k) => sel[k.id].classList.toggle("kk-ubah", sel[k.id].value !== awal[k.id]));
        infoUbah.textContent = ub.length ? `${ub.length} perubahan belum disimpan` : "Tidak ada perubahan";
        btnSimpan.disabled = btnBatal.disabled = !ub.length;
        dirty = ub.length > 0;
        const beban = {};
        kel.forEach((k) => { const v = sel[k.id].value; if (v) { (beban[v] ||= { kel: 0, mhs: 0 }); beban[v].kel++; beban[v].mhs += (angBy[k.id] || []).length; } });
        const baris = Object.entries(beban).map(([id, b]) => ({ d: namaDosen[id] || { nama: "?" }, ...b }))
          .sort((a, b) => b.kel - a.kel || String(a.d.nama).localeCompare(String(b.d.nama), "id"));
        const kosong = kel.filter((k) => !sel[k.id].value).length;
        isiUlang(bebanBox, h("details", { class: "card kk-beban" },
          h("summary", null, h("b", { text: "Beban dosen" }), h("span", { class: "muted small", text: ` · ${baris.length} dosen · ${kosong} kelompok belum ada pembimbing` })),
          h("div", { class: "table-wrap", style: { marginTop: "10px" } }, h("table", { class: "data" },
            h("thead", null, h("tr", null, h("th", { text: "Dosen" }), h("th", { class: "num", text: "Kelompok" }), h("th", { class: "num", text: "Mahasiswa" }))),
            h("tbody", null, baris.map((x) => h("tr", null, h("td", null, h("b", { text: x.d.kode_dosen || "" }), " ", x.d.nama),
              h("td", { class: "num", text: x.kel }), h("td", { class: "num", text: x.mhs }))))))));
      }
      const mDosen = h("select", { class: "input", "aria-label": "Dosen untuk isi massal" }, opsi("", "— kosongkan —"));
      function terapkanMassal() {
        const dipilih = kel.filter((k) => cek[k.id].checked);
        if (!dipilih.length) return toast("Centang dulu kelompok yang akan diisi.");
        let lewat = 0;
        dipilih.forEach((k) => {
          if (sel[k.id].disabled) { lewat++; return; }
          if (mDosen.value && !Array.from(sel[k.id].options).some((o) => o.value === mDosen.value)) sel[k.id].append(...opsi(mDosen.value).slice(1).filter((o) => o.value === mDosen.value));
          sel[k.id].value = mDosen.value;
        });
        segar();
        toast(`${dipilih.length - lewat} kelompok diisi${lewat ? `, ${lewat} dilewati (nilai sudah final)` : ""}. Klik “Simpan perubahan”.`);
      }
      const cekSemua = h("input", { type: "checkbox", "aria-label": "Pilih semua kelompok", on: { change: (e) => kel.forEach((k) => { cek[k.id].checked = e.target.checked; }) } });
      const tbody = h("tbody", null, kel.map((k) => {
        cek[k.id] = h("input", { type: "checkbox", "aria-label": `Pilih kelompok ${k.no}` });
        sel[k.id] = h("select", { class: "input kk-pilih", disabled: beku || kunci[k.id], "aria-label": `Pembimbing kelompok ${k.no}`,
          title: kunci[k.id] ? "Nilai sudah final — buka kunci dulu untuk mengganti pembimbing" : "", on: { change: segar } }, opsi(awal[k.id]));
        const nama = angBy[k.id] || [];
        return h("tr", null,
          h("td", null, cek[k.id]),
          h("td", { class: "nowrap" }, h("b", { text: "Kel " + k.no })),
          h("td", { class: "small" }, h("div", { text: nama.slice(0, 3).join(", ") + (nama.length > 3 ? ` +${nama.length - 3}` : "") || "—" }),
            h("div", { class: "muted", text: k.instansi || "instansi belum diisi" })),
          h("td", null, sel[k.id], kunci[k.id] ? h("span", { class: "badge ok kk-mini", text: "final" }) : null));
      }));
      async function simpan() {
        const ub = perubahan();
        if (!ub.length) return;
        try {
          btnSimpan.disabled = true;
          const res = await q(SP().rpc("kp_atur_pembimbing", { p_periode_id: periode.id, p_data: ub }));
          dirty = false;
          if (res.galat && res.galat.length) toast(res.galat.map((g) => g.pesan).join(" "), "bad");
          toast(`${res.diubah} kelompok diperbarui.`, "ok");
          onUbah && onUbah();
        } catch (e) { toast(pesanError(e), "bad"); btnSimpan.disabled = false; }
      }
      const wrap = h("div", null,
        beku ? h("div", { class: "notice info", text: "Periode dikunci; pembimbing tidak dapat diubah." }) : null,
        h("p", { class: "muted", style: { marginBottom: "10px" },
          text: "Pilih dosen pembimbing tiap kelompok, atau centang beberapa kelompok lalu pakai “Isi massal”. Perubahan tersimpan setelah klik “Simpan perubahan”. Dosen pembimbing menilai komponen Dosen dan memeriksa nilai Instansi." }),
        beku ? null : h("div", { class: "toolbar kk-massal" }, h("b", { text: "Isi massal:" }), mDosen,
          h("button", { class: "btn btn-outline btn-sm", type: "button", text: "Terapkan ke kelompok tercentang", on: { click: terapkanMassal } })),
        h("div", { class: "table-wrap" }, h("table", { class: "data kk-penilai" },
          h("thead", null, h("tr", null, h("th", null, cekSemua), h("th", { text: "Kelompok" }), h("th", { text: "Anggota & instansi" }), h("th", { text: "Dosen pembimbing" }))), tbody)),
        bebanBox,
        beku ? null : h("div", { class: "scorebar" }, infoUbah, h("div", { class: "actions" }, btnBatal, btnSimpan)));
      segar();
      return wrap;
    }

    /* --------------------------------------------------------- RESPONS GOOGLE FORM */
    /* ------------------------------------------------ Email terima kasih penilaian (17 Des 2026)
     * Trigger DB mengantrekan email saat dosen pembimbing mengirim & mengunci nilai; GAS akun official mengirim (CC admin KP). */
    async function panelEmail() {
      const d = await q(SP().rpc("kp_email_admin", { p_batas: 200 }));
      const g = d.pengaturan || {}, gw = d.gerbang || {}, jml = d.jumlah || {};
      const wadah = h("div");
      const segar = async () => isiUlang(wadah, await panelEmail());
      const tglJam = (iso) => iso ? new Date(iso).toLocaleString("id-ID", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) : "—";
      const gasHidup = gw.kontak_at && (Date.now() - new Date(gw.kontak_at).getTime()) < 30 * 60 * 1000;

      // --- sakelar & pengaturan
      const cek = h("input", { type: "checkbox", checked: !!g.aktif, "aria-label": "Kirim email terima kasih otomatis" });
      const stAktif = h("span", { class: "badge " + (g.aktif ? "ok" : "dim"), text: g.aktif ? "Aktif" : "Mati" });
      cek.addEventListener("change", async () => {
        const nyala = cek.checked;
        if (nyala && !gasHidup) {
          const ok = await dialog({ title: "Nyalakan email terima kasih?", ok: "Nyalakan",
            body: gw.ada_token ? "GAS pengirim belum menghubungi SIPINTAS dalam 30 menit terakhir. Email tetap masuk antrean dan terkirim setelah GAS berjalan."
                                : "Token GAS pengirim belum dibuat. Email akan menunggu di antrean sampai GAS di akun official terpasang (langkah di bawah)." });
          if (!ok) { cek.checked = false; return; }
        }
        try { await q(SP().rpc("kp_email_atur", { p: { aktif: nyala } })); toast(nyala ? "Email terima kasih dinyalakan." : "Email terima kasih dimatikan.", "ok"); segar(); }
        catch (e) { cek.checked = !nyala; toast(pesanError(e), "bad"); }
      });
      const fCc = h("input", { class: "input", value: (g.cc || []).join(", "), placeholder: "sigitm@ugm.ac.id", "aria-label": "CC" });
      const fBalas = h("input", { class: "input", type: "email", value: g.balas_ke || "", placeholder: "sigitm@ugm.ac.id", "aria-label": "Balas ke" });
      const fNama = h("input", { class: "input", value: g.nama_pengirim || "", "aria-label": "Nama pengirim" });
      async function simpan() {
        try {
          await q(SP().rpc("kp_email_atur", { p: { cc: fCc.value, balas_ke: fBalas.value, nama_pengirim: fNama.value } }));
          toast("Pengaturan email disimpan.", "ok"); segar();
        } catch (e) { toast(pesanError(e), "bad"); }
      }
      const kartuAtur = h("div", { class: "card" },
        h("div", { class: "split" },
          h("div", null, h("h2", { style: { marginBottom: "2px" }, text: "Email terima kasih ke dosen pembimbing" }),
            h("p", { class: "muted small", style: { margin: 0 }, text: "Dikirim akun departemen setiap dosen pembimbing mengirim & mengunci nilai KP, untuk bukti penilaian (honorarium)." })),
          h("label", { class: "kk-switch" }, cek, "Kirim otomatis ", stAktif)),
        h("ul", { class: "kk-list", style: { maxHeight: "none", margin: "10px 0 12px" } },
          h("li", { text: "Isi: nama mahasiswa kelompok, lokasi/instansi KP (+ alamat), pelaksanaan, judul realisasi, tanggal penilaian, dan nilai dosen pembimbing per mahasiswa." }),
          h("li", { text: "Hanya saat nilai dikirim oleh dosen pembimbingnya sendiri. Nilai yang diinput admin atas nama dosen tidak memicu email." }),
          h("li", { text: "Bila kunci dibuka lalu dosen mengirim ulang, terkirim email “Pembaruan” dengan nilai terbaru." })),
        h("div", { class: "form-grid" },
          h("div", { class: "field span-all" }, h("label", { text: "CC (pisahkan dengan koma, maks. 5)" }), fCc),
          h("div", { class: "field" }, h("label", { text: "Balasan dosen dikirim ke" }), fBalas),
          h("div", { class: "field" }, h("label", { text: "Nama pengirim" }), fNama)),
        h("div", { style: { marginTop: "12px", display: "flex", gap: "12px", alignItems: "center", flexWrap: "wrap" } },
          h("button", { class: "btn btn-primary", type: "button", text: "Simpan pengaturan", on: { click: simpan } }),
          g.diubah_at ? h("span", { class: "muted small", text: `Terakhir diubah ${tglJam(g.diubah_at)} oleh ${g.diubah_oleh || "—"}` }) : null));

      // --- GAS pengirim
      async function buatToken() {
        const ok = await dialog({ title: gw.ada_token ? "Buat token baru?" : "Buat token GAS?", ok: "Buat token", danger: !!gw.ada_token,
          body: gw.ada_token ? "Token lama langsung tidak berlaku. Script Properties GAS pengirim harus diperbarui dengan token baru."
                             : "Token dipakai Google Apps Script (akun official) untuk mengambil antrean email. Token tidak bisa membaca data lain." });
        if (!ok) return;
        try {
          const tok = await q(SP().rpc("kp_email_buat_token"));
          const dlg = $("#dialog");
          const url = (window.MyDTGD && MyDTGD.db && MyDTGD.db.supabaseUrl) || "";
          const kunci = (window.MyDTGD && MyDTGD.db && MyDTGD.db.supabaseKey) || "";
          const baris = (l, v) => h("div", { class: "field span-all" }, h("label", { text: l }),
            h("div", { class: "kp-salin" }, h("code", { text: v }), h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Salin", on: { click: () => salin(v) } })));
          isiUlang(dlg, h("div", { class: "dlg-body" }, h("h2", { text: "Token GAS email penilaian" }),
            h("div", { class: "notice warn", text: "Token hanya ditampilkan sekali. Simpan di Script properties GAS; jangan dibagikan atau ditulis di kode." }),
            h("div", { class: "form-grid" }, baris("KP_EMAIL_TOKEN", tok), url ? baris("SUPABASE_URL", url) : null, kunci ? baris("SUPABASE_KEY (publishable)", kunci) : null)),
            h("div", { class: "dlg-foot" }, h("button", { class: "btn btn-primary", type: "button", text: "Selesai", on: { click: () => { dlg.close(); segar(); } } })));
          dlg.oncancel = () => segar();
          dlg.showModal();
        } catch (e) { toast(pesanError(e), "bad"); }
      }
      const kartuGas = h("div", { class: "card" },
        h("div", { class: "split" },
          h("div", null, h("h2", { style: { marginBottom: "2px" }, text: "Pengirim (Google Apps Script akun official)" }),
            h("div", { class: "small" },
              gw.ada_token ? h("span", { class: "badge ok", text: "Token aktif" }) : h("span", { class: "badge warn", text: "Belum ada token" }), " ",
              gw.kontak_at ? h("span", { class: "badge " + (gasHidup ? "ok" : "warn"), text: gasHidup ? "GAS terhubung" : "GAS lama tidak menghubungi" }) : h("span", { class: "badge dim", text: "GAS belum pernah menghubungi" }),
              h("div", { class: "muted", style: { marginTop: "4px" },
                text: `Kontak terakhir: ${tglJam(gw.kontak_at)}${gw.kuota_sisa != null ? ` · sisa kuota email hari ini ${gw.kuota_sisa}` : ""}${gw.versi_gas ? ` · ${gw.versi_gas}` : ""}` }),
              gw.galat_terakhir ? h("div", { class: "notice bad", style: { marginTop: "6px" }, text: "Galat terakhir GAS: " + gw.galat_terakhir }) : null)),
          h("button", { class: "btn btn-outline", type: "button", text: gw.ada_token ? "Buat token baru" : "Buat token GAS", on: { click: buatToken } })),
        h("details", { class: "kp-langkah", open: !gw.kontak_at },
          h("summary", { text: "Langkah memasang GAS pengirim (sekali)" }),
          h("ol", { class: "kk-list", style: { maxHeight: "none", margin: "8px 0 0" } },
            h("li", { text: "Login sebagai geodesi@ugm.ac.id → script.google.com → New project “SIPINTAS KP Email Penilaian” → tempel isi supabase/tools/gas/KP_Email_Penilaian.gs." }),
            h("li", { text: "Project Settings → Time zone Jakarta; Script properties: SUPABASE_URL, SUPABASE_KEY (publishable), KP_EMAIL_TOKEN (tombol di atas)." }),
            h("li", { text: "Jalankan cekKoneksi() lalu izinkan akses Gmail. Status di atas berubah menjadi “GAS terhubung”." }),
            h("li", { text: "Jalankan pasangPemicu() (antrean diproses tiap 5 menit), lalu nyalakan “Kirim otomatis”." }),
            h("li", { text: "Schema “gerbang” sudah diekspos untuk webhook Google Form; tidak perlu pengaturan Supabase tambahan." }))));

      // --- riwayat
      const LBL = { antre: ["Menunggu", "warn"], proses: ["Diproses", "warn"], terkirim: ["Terkirim", "ok"], gagal: ["Gagal", "bad"], batal: ["Dibatalkan", "dim"] };
      const fr = stK("email", { saring: "", cari: "", page: 1, size: 20 });
      const daftar = d.antrean || [];
      const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
      function isiTabel() {
        const c = fr.cari.toLowerCase();
        const rows = daftar.filter((r) => (!fr.saring || (fr.saring === "antre" ? ["antre", "proses"].includes(r.status) : r.status === fr.saring))
          && (!c || [r.dosen, r.kepada, r.instansi, "kelompok " + r.kelompok_no, r.periode].some((x) => String(x || "").toLowerCase().includes(c))));
        info.textContent = `${rows.length} dari ${daftar.length} email${daftar.length >= 200 ? " (200 terbaru)" : ""}`;
        isiUlang(tbody, ...potong(rows, fr).map((r) => h("tr", null,
          h("td", { class: "small nowrap", text: tglJam(r.dibuat_at) }),
          h("td", { class: "small" }, h("div", { text: `KP ${r.periode || "—"} · Kel. ${r.kelompok_no ?? "—"}` }), h("div", { class: "muted kp-inst-cell", title: r.instansi || "", text: r.instansi || "—" })),
          h("td", { class: "small" }, h("div", { text: r.dosen || "—" }), h("div", { class: "muted", text: r.kepada + ((r.cc || []).length ? " · CC " + r.cc.join(", ") : "") })),
          h("td", { class: "small nowrap", text: r.tanggal_penilaian ? tgl(r.tanggal_penilaian) : "—" }),
          h("td", { class: "small" }, h("span", { class: "badge " + LBL[r.status][1], text: LBL[r.status][0] }),
            r.jenis === "pembaruan" ? h("span", { class: "badge dim", style: { marginLeft: "4px" }, text: "Pembaruan" }) : null,
            r.status === "terkirim" && r.dikirim_at ? h("div", { class: "muted", text: tglJam(r.dikirim_at) }) : null,
            r.galat && r.status !== "terkirim" ? h("div", { class: "muted", text: r.galat }) : null),
          h("td", { class: "nowrap" },
            h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Isi", on: { click: () => isiEmail(r) } }),
            ["gagal", "terkirim", "batal"].includes(r.status) ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Kirim ulang", on: { click: () => kirimUlang(r) } }) : null,
            ["antre", "gagal"].includes(r.status) ? h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Batalkan", on: { click: () => batalkan(r) } }) : null))));
        if (!rows.length) isiUlang(tbody, h("tr", null, h("td", { colspan: 6, class: "muted", text: daftar.length ? "Tidak ada email yang cocok." : "Belum ada email penilaian." })));
        isiUlang(pagerBox, pager(rows.length, fr, isiTabel, [20, 50, 100]));
      }
      function isiEmail(r) {
        const x = r.data || {}, mhs = x.mahasiswa || [];
        dialog({ title: `Email ${r.jenis === "pembaruan" ? "pembaruan " : ""}· Kelompok ${x.kelompok_no ?? "—"}`, body: null, ok: "Tutup" });
        const body = $("#dialog .dlg-body");
        $("#dialog .dlg-foot .btn-outline").hidden = true;
        body.append(
          h("p", { class: "muted small", text: `Kepada ${r.kepada}${(r.cc || []).length ? " · CC " + r.cc.join(", ") : ""}` }),
          h("dl", { class: "kv" },
            h("dt", { text: "Dosen pembimbing" }), h("dd", { text: (x.dosen && x.dosen.nama) || "—" }),
            h("dt", { text: "Lokasi KP" }), h("dd", { text: [x.instansi, x.alamat_instansi].filter(Boolean).join(" · ") || "—" }),
            h("dt", { text: "Pelaksanaan" }), h("dd", { text: rentang(x) }),
            h("dt", { text: x.judul_realisasi ? "Judul realisasi" : "Judul (usulan)" }), h("dd", { text: x.judul_realisasi || x.judul_usulan || "—" }),
            h("dt", { text: "Tanggal penilaian" }), h("dd", { text: x.tanggal_penilaian ? tgl(x.tanggal_penilaian) : "—" })),
          h("div", { class: "table-wrap", style: { marginTop: "10px" } }, h("table", { class: "data" },
            h("thead", null, h("tr", null, ["No", "NIM", "Nama", "Nilai dosen"].map((t) => h("th", { text: t })))),
            h("tbody", null, mhs.map((m, i) => h("tr", null, h("td", { class: "muted", text: i + 1 }), h("td", { class: "nowrap", text: m.nim || "—" }),
              h("td", { text: m.nama }), h("td", { class: "num", text: m.nilai == null ? "—" : f2(m.nilai) })))))),
          h("p", { class: "muted small", text: "Isi email tersalin saat nilai dikirim. “Kirim ulang” memakai data dan nilai terbaru." }));
      }
      async function kirimUlang(r) {
        const ok = await dialog({ title: "Kirim ulang email?", ok: "Kirim ulang",
          body: `Email terima kasih untuk ${r.dosen || r.kepada} (Kelompok ${r.kelompok_no ?? "—"}) dimasukkan lagi ke antrean dengan data & nilai terbaru.` });
        if (!ok) return;
        try { await q(SP().rpc("kp_email_kirim_ulang", { p_id: r.id })); toast("Email masuk antrean.", "ok"); segar(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      async function batalkan(r) {
        const ok = await dialog({ title: "Batalkan email?", ok: "Batalkan email", danger: true,
          body: `Email untuk ${r.dosen || r.kepada} (Kelompok ${r.kelompok_no ?? "—"}) tidak akan dikirim.` });
        if (!ok) return;
        try { await q(SP().rpc("kp_email_batal", { p_id: r.id })); toast("Email dibatalkan.", "ok"); segar(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      const fCari = h("input", { class: "input", type: "search", placeholder: "Cari dosen, instansi, kelompok…", value: fr.cari, "aria-label": "Cari email",
        on: { input: () => { fr.cari = fCari.value; fr.page = 1; isiTabel(); } } });
      const fSaring = h("select", { class: "input", "aria-label": "Status email", on: { change: () => { fr.saring = fSaring.value; fr.page = 1; isiTabel(); } } },
        [["", "Semua status"], ["antre", "Menunggu"], ["terkirim", "Terkirim"], ["gagal", "Gagal"], ["batal", "Dibatalkan"]].map(([v, l]) => h("option", { value: v, text: l, selected: v === fr.saring })));
      const kartuRiwayat = h("div", { class: "card" },
        h("h2", { text: "Riwayat email" }),
        h("div", { class: "stats" },
          h("div", { class: "stat" + (jml.antre ? " warn" : "") }, h("b", { text: jml.antre || 0 }), h("span", { text: "Menunggu" })),
          h("div", { class: "stat" }, h("b", { text: jml.terkirim || 0 }), h("span", { text: "Terkirim" })),
          h("div", { class: "stat" + (jml.gagal ? " warn" : "") }, h("b", { text: jml.gagal || 0 }), h("span", { text: "Gagal" })),
          h("div", { class: "stat" }, h("b", { text: jml.batal || 0 }), h("span", { text: "Dibatalkan" }))),
        h("div", { class: "toolbar" }, fCari, fSaring, info),
        h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Dibuat", "Kelompok", "Dosen", "Tgl penilaian", "Status", ""].map((t) => h("th", { text: t })))), tbody)),
        pagerBox);
      isiTabel();
      isiUlang(wadah, kartuAtur, kartuGas, kartuRiwayat);
      return wadah;
    }

    async function panelRespon(periode, komp) {
      const kIns = komp.find((k) => k.kode === "instansi") || {};
      const [respon, token] = await Promise.all([
        q(SP().from("v_kp_respon").select("*").order("dikirim_at", { ascending: false })),
        q(SP().rpc("kp_status_token_gform")).catch(() => null),
      ]);
      const fr = stK("respon", { cari: "", saring: "", page: 1, size: 20 });
      const tbody = h("tbody"), pagerBox = h("div"), info = h("span", { class: "muted small" });
      const stR = (r) => !r.mahasiswa_id ? "tidak" : r.dipakai ? "dipakai" : "baru";
      const LBL = { tidak: ["NIM tidak cocok", "bad"], baru: ["Belum dipakai", "warn"], dipakai: ["Sudah dipakai", "ok"] };
      function isiTabel() {
        const c = fr.cari.toLowerCase();
        const rows = respon.filter((r) => (!c || [r.nama_mahasiswa, r.nim_teks, r.nim, r.nama_terdaftar, r.nama_penilai, r.email_penilai, r.instansi]
          .some((x) => String(x || "").toLowerCase().includes(c))) && (!fr.saring || stR(r) === fr.saring));
        info.textContent = `${rows.length} dari ${respon.length} respons`;
        isiUlang(tbody, ...potong(rows, fr).map((r) => {
          const st = stR(r);
          const dariPeriodeLain = r.periode_id && r.periode_id !== periode.id;
          return h("tr", null,
            h("td", { class: "small nowrap", text: r.dikirim_at ? new Date(r.dikirim_at).toLocaleString("id-ID", { dateStyle: "medium", timeStyle: "short" }) : "—" }),
            h("td", null, h("div", { text: r.nama_mahasiswa || "—" }), h("div", { class: "muted small", text: "NIM di form: " + r.nim_teks }),
              r.mahasiswa_id && r.nim !== r.nim_teks ? h("div", { class: "small", text: "→ " + (r.nim || "") + " " + (r.nama_terdaftar || "") }) : null),
            h("td", { class: "small" }, r.kelompok_no ? h("span", { text: (dariPeriodeLain ? "Periode lain · " : "") + "Kel " + r.kelompok_no }) : h("span", { class: "muted", text: r.mahasiswa_id ? "belum di kelompok KP" : "—" }),
              r.pembimbing_nama ? h("div", { class: "muted", text: r.pembimbing_nama }) : null),
            h("td", { class: "small" }, h("div", { text: r.nama_penilai || "—" }), h("div", { class: "muted", text: r.email_penilai || "" })),
            h("td", { class: "small nowrap", title: "Skor form (1–" + Number(kIns.skala_respon || 10) + ")", text: (r.skor || []).join(" · ") }),
            h("td", null, h("span", { class: "badge " + LBL[st][1], text: LBL[st][0] })),
            h("td", { class: "nowrap" },
              h("button", { class: "btn btn-ghost btn-sm", type: "button", text: r.mahasiswa_id ? "Ubah tautan" : "Tautkan", on: { click: () => tautkan(r) } }),
              h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Hapus", on: { click: () => hapus(r) } })));
        }));
        isiUlang(pagerBox, pager(rows.length, fr, isiTabel, [20, 50, 100]));
      }
      async function tautkan(r) {
        const nim = await dialog({ title: "Tautkan respons ke mahasiswa", ok: "Simpan",
          body: `Respons untuk “${r.nama_mahasiswa || "—"}” (NIM di form: ${r.nim_teks}). Isi NIM yang benar; kosongkan untuk melepas tautan.`,
          input: { label: "NIM mahasiswa (mis. 23/521212/TK/57490)", placeholder: r.nim || "" } });
        if (nim === false) return;
        try { await q(SP().rpc("kp_tautkan_respon", { p_respon_id: r.id, p_nim: nim || null })); toast("Tautan respons disimpan.", "ok"); segar(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      async function hapus(r) {
        const ok = await dialog({ title: "Hapus respons?", danger: true, ok: "Hapus",
          body: `Respons ${r.nama_mahasiswa || r.nim_teks} dari ${r.nama_penilai || r.email_penilai || "—"} dihapus dari SIPINTAS (spreadsheet Google Form tidak berubah). Nilai yang sudah disimpan tidak ikut terhapus.` });
        if (!ok) return;
        try { await q(SP().from("kp_respon_instansi").delete().eq("id", r.id)); toast("Respons dihapus.", "ok"); segar(); }
        catch (e) { toast(pesanError(e), "bad"); }
      }
      const wadah = h("div");
      async function segar() { isiUlang(wadah, await panelRespon(periode, komp)); }

      // --- webhook
      const tokenInfo = token && token.ada
        ? h("span", null, h("span", { class: "badge ok", text: "Token aktif" }), " ", h("span", { class: "muted small", text: `dibuat ${new Date(token.dibuat_at).toLocaleString("id-ID", { dateStyle: "medium", timeStyle: "short" })} oleh ${token.dibuat_oleh || "—"}` }))
        : h("span", { class: "badge warn", text: "Belum ada token" });
      async function buatToken() {
        const ok = await dialog({ title: token && token.ada ? "Buat token baru?" : "Buat token webhook?", ok: "Buat token", danger: !!(token && token.ada),
          body: token && token.ada ? "Token lama langsung tidak berlaku. Script GAS di spreadsheet respons harus diperbarui dengan token baru." : "Token dipakai Google Apps Script untuk mengirim respons form ke SIPINTAS." });
        if (!ok) return;
        try {
          const tok = await q(SP().rpc("kp_buat_token_gform"));
          const dlg = $("#dialog");
          const url = (window.MyDTGD && MyDTGD.db && MyDTGD.db.supabaseUrl) || "";
          const kunci = (window.MyDTGD && MyDTGD.db && MyDTGD.db.supabaseKey) || "";
          const baris = (l, v) => h("div", { class: "field span-all" }, h("label", { text: l }),
            h("div", { class: "kp-salin" }, h("code", { text: v }), h("button", { class: "btn btn-ghost btn-sm", type: "button", text: "Salin", on: { click: () => salin(v) } })));
          isiUlang(dlg, h("div", { class: "dlg-body" }, h("h2", { text: "Token webhook Google Form" }),
            h("div", { class: "notice warn", text: "Token hanya ditampilkan sekali. Simpan di Script properties GAS; jangan dibagikan atau ditulis di kode." }),
            h("div", { class: "form-grid" }, baris("KP_TOKEN", tok), url ? baris("SUPABASE_URL", url) : null, kunci ? baris("SUPABASE_KEY (publishable)", kunci) : null)),
            h("div", { class: "dlg-foot" }, h("button", { class: "btn btn-primary", type: "button", text: "Selesai", on: { click: () => { dlg.close(); segar(); } } })));
          dlg.oncancel = () => segar();
          dlg.showModal();
        } catch (e) { toast(pesanError(e), "bad"); }
      }
      const webhook = h("div", { class: "card" },
        h("div", { class: "split" }, h("div", null, h("h2", { style: { marginBottom: "2px" }, text: "Otomatis dari Google Form (webhook)" }), tokenInfo),
          h("button", { class: "btn btn-outline", type: "button", text: token && token.ada ? "Buat token baru" : "Buat token", on: { click: buatToken } })),
        h("ol", { class: "kk-list", style: { maxHeight: "none", margin: "10px 0 0" } },
          h("li", { text: "Buka spreadsheet respons Google Form → Extensions → Apps Script, tempel isi supabase/tools/gas/kp_form_instansi_webhook.gs." }),
          h("li", { text: "Project Settings → Script properties: isi SUPABASE_URL, SUPABASE_KEY (publishable), dan KP_TOKEN (tombol di atas)." }),
          h("li", { text: "Triggers → Add trigger → kirimRespon · From spreadsheet · On form submit. Jalankan kirimSemua() sekali untuk respons lama." }),
          h("li", { text: "Supabase → Data API → Exposed schemas: tambahkan “gerbang”. Token hanya bisa menambah respons, tidak bisa membaca data." })));

      // --- unggah CSV respons
      function siapkanRespon(teks) {
        const { sep, rows } = uraiCsv(teks);
        if (rows.length < 2) throw new Error("File harus berisi baris judul dan minimal satu baris data.");
        const judul = rows[0];
        const { peta, abaikan } = petaKolom(judul, ALIAS_RESPON);
        const iSkor = judul.map((j, i) => (/^materipenilaian/.test(kunciKolom(j)) || /^s\d{1,2}$/.test(kunciKolom(j)) ? i : -1)).filter((i) => i >= 0);
        if (!("nim" in peta)) throw new Error("Kolom “NIM” tidak ditemukan di baris judul.");
        if (!iSkor.length) throw new Error("Kolom skor (“Materi Penilaian: …” atau s1, s2, …) tidak ditemukan.");
        const data = rows.slice(1).map((r, i) => {
          const o = { baris: i + 2 };
          Object.entries(peta).forEach(([k, idx]) => { o[k] = String(r[idx] ?? "").trim(); });
          o.skor = iSkor.map((idx) => String(r[idx] ?? "").trim());
          return o;
        }).filter((o) => o.nim);
        return { data, sep, abaikan: abaikan.filter((j) => !/^materi\s*penilaian/i.test(j) && !/^s\d+$/i.test(j.trim())), kolom: [...Object.keys(peta), `skor (${iSkor.length} butir)`] };
      }
      const unggah = kotakUnggah({
        judul: "Unggah respons (CSV)",
        placeholder: "Timestamp,Email Address,Nama Mahasiswa,NIM,…,Materi Penilaian: Kerajinan, kedisiplinan,…\n(atau Google Sheets respons → File → Download → CSV)",
        siapkan: siapkanRespon,
        kirim: (p, simpan) => q(SP().rpc("kp_impor_respon", { p_baris: p.data, p_simpan: simpan })),
        ringkasan: [["baris", "Baris"], ["baru", "Respons baru"], ["sudah_ada", "Sudah ada (dilewati)"], ["cocok", "NIM cocok"], ["galat", "Galat"]],
        konfirmasi: () => "Respons baru disimpan; respons yang sudah ada dilewati. Nilai tidak berubah sampai dosen memuat dan mengirimnya.",
        onSimpan: segar,
      });

      const n = (s) => respon.filter((r) => stR(r) === s).length;
      isiUlang(wadah,
        h("div", { class: "stats" },
          h("div", { class: "stat" }, h("b", { text: respon.length }), h("span", { text: "Respons tersimpan" })),
          h("div", { class: "stat" }, h("b", { text: n("dipakai") }), h("span", { text: "Sudah dipakai dosen" })),
          h("div", { class: "stat warn" }, h("b", { text: n("baru") }), h("span", { text: "Belum dipakai" })),
          h("div", { class: "stat" + (n("tidak") ? " warn" : "") }, h("b", { text: n("tidak") }), h("span", { text: "NIM tidak cocok" }))),
        h("div", { class: "toolbar" },
          h("input", { class: "input grow", type: "search", placeholder: "Cari mahasiswa, NIM, pembimbing instansi…", value: fr.cari, on: { input: (e) => { fr.cari = e.target.value; fr.page = 1; isiTabel(); } } }),
          h("select", { class: "input", "aria-label": "Saring respons", on: { change: (e) => { fr.saring = e.target.value; fr.page = 1; isiTabel(); } } },
            [["", "Semua respons"], ["tidak", "NIM tidak cocok"], ["baru", "Belum dipakai"], ["dipakai", "Sudah dipakai"]].map(([k, v]) => h("option", { value: k, text: v, selected: fr.saring === k }))),
          info),
        respon.length ? h("div", { class: "table-wrap" }, h("table", { class: "data" },
          h("thead", null, h("tr", null, ["Dikirim", "Mahasiswa", "Kelompok", "Pembimbing instansi", "Skor form", "Status", ""].map((t) => h("th", { text: t })))), tbody))
          : h("div", { class: "empty", text: "Belum ada respons Google Form." }),
        respon.length ? pagerBox : null,
        h("div", { class: "grid grid-2", style: { marginTop: "16px", alignItems: "start" } }, webhook, unggah));
      if (respon.length) isiTabel();
      return wadah;
    }

    async function panelKomponen(periode, komp) {
      const butir = await butirKomponen(komp);
      async function atur(k, buka, el) {
        try { await q(SP().rpc("kp_atur_komponen", { p_komponen_id: k.id, p_dibuka: buka })); k.dibuka = buka; toast(`${k.peran_penilai || k.nama} ${buka ? "dibuka" : "ditutup"}.`, "ok"); }
        catch (e) { el.checked = !buka; toast(pesanError(e), "bad"); }
      }
      return h("div", null,
        h("p", { class: "muted", style: { marginBottom: "12px" }, text: "Komponen yang dibuka dapat diisi dosen pembimbing dari kartu penilaiannya. Bobot dan rubrik hanya dapat diubah superadmin." }),
        h("div", { class: "grid grid-2", style: { marginBottom: "16px" } }, komp.map((k) => {
          const sw = h("input", { type: "checkbox", checked: k.dibuka, disabled: periode.dikunci, on: { change: (e) => atur(k, e.target.checked, e.target) } });
          return h("div", { class: "card" },
            h("div", { class: "split" },
              h("div", null, h("h2", { style: { marginBottom: "2px" }, text: k.peran_penilai || k.nama }),
                h("span", { class: "muted small", text: `${Number(k.bobot)}% nilai akhir · ${k.jumlah_butir} CPMK` + (k.kode === "instansi" ? ` · skala form 1–${Number(k.skala_respon)}` : "") })),
              h("label", { class: "kk-switch" }, sw, h("span", { text: "Dibuka" }))));
        })),
        komp.map((k) => h("div", { class: "card" }, h("h2", { text: `Rubrik ${k.peran_penilai || k.nama} (${butir.filter((b) => b.komponen_id === k.id).length})` }),
          h("div", { class: "table-wrap" }, h("table", { class: "data" }, h("thead", null, h("tr", null, ["CPMK", k.kode === "instansi" ? "SO" : "PI", "Aspek", "Rubrik"].map((t) => h("th", { text: t })))),
            h("tbody", null, butir.filter((b) => b.komponen_id === k.id).map((b) => h("tr", null, h("td", { class: "nowrap", text: b.clo || "CPMK-" + b.no }),
              h("td", { class: "nowrap", text: b.pi || "—" }),
              h("td", null, h("div", { text: b.uraian }), b.label_form ? h("div", { class: "muted small", text: "Google Form: " + b.label_form }) : null),
              h("td", { class: "small" }, Array.isArray(b.rubrik) ? h("details", { class: "kk-rubrik" }, h("summary", { text: "4 tingkat" }),
                h("ul", null, b.rubrik.map((t, i) => h("li", null, h("b", { text: LEVEL[i] || "" }), h("span", { text: t }))))) : "—")))))))));
    }

    /* ================================================================ HUB & ROUTER */
    async function jumlahMenunggu() {
      const rows = await q(SP().from("v_kp_kartu").select("penilaian,periode_dikunci"));
      return rows.filter((r) => !r.periode_dikunci && (r.penilaian || []).some((p) => p.dibuka && p.status !== "final")).length;
    }
    async function route(s) {
      if (!s.length) return viewBeranda();
      if (s[0] === "nilai" && s[1]) return viewNilai(s[1]);
      if (s[0] === "rekap") return viewRekap();
      if (s[0] === "admin") return viewAdmin();
      return halamanError("Halaman tidak ditemukan", "Alamat yang Anda buka tidak tersedia.", h("a", { class: "btn btn-primary", href: KR(), text: "Ke Kerja Praktik" }));
    }
    return { route, jumlahMenunggu, sedangMengubah: () => dirty, batalUbah: () => { dirty = false; } };
  };
})();
