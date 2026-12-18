/* ==========================================================================
   Hub Mahasiswa — tab SKRIPSI: log bimbingan (aplikasi core skripsilog; pola-jembatan-mydtgd.md)
   --------------------------------------------------------------------------
   Setelah dosen pembimbing skripsi (DPS) ditetapkan, mahasiswa mencatat bimbingan: bimbingan ke-, tanggal, topik,
   catatan, tautan dokumentasi (opsional), dan progres (%). Catatan TIDAK dapat diubah/dihapus mahasiswa; dosen
   pembimbing menanggapi, mengubah, dan menghapusnya di SIPINTAS (Skripsi → Bimbingan). Admin, pemantau, dan pejabat
   memantau di SIPINTAS. Data lewat RPC sipintas.bimbingan_hub_saya / bimbingan_catat (tabel tidak dibuka langsung).
   Status: DRAF — superadmin & mahasiswa uji coba (akses per orang) sampai akses_dasar skripsilog diresmikan.
   ========================================================================== */
(function () {
  "use strict";
  window.HubModul = window.HubModul || {};

  const STATUS = { bimbingan: "Bimbingan (pra-proposal)", seminar_proposal: "Seminar Proposal", revisi_proposal: "Revisi Proposal",
    seminar_akhir: "Seminar Akhir", revisi_akhir: "Revisi Skripsi", selesai: "Selesai", batal: "Batal" };

  function barProgres(h, v) {
    if (v === null || v === undefined) return h("span", { class: "muted", text: "—" });
    return h("span", { class: "bar-progres", title: `Progres ${v}%` }, h("i", null, h("span", { style: { width: Math.max(0, Math.min(100, v)) + "%" } })), h("b", { text: v + "%" }));
  }

  async function tampilkan({ api: A }) {
    const h = A.h;
    let d;
    try { d = await A.rpc("bimbingan_hub_saya"); }
    catch (e) { return A.halamanError("Tidak dapat memuat log bimbingan", A.pesanError(e)); }
    if (!d) return A.halamanError("Belum dibuka", "Log bimbingan skripsi belum dibuka untuk akun Anda.");
    gambar();

    function gambar() {
      const t = d.ta, log = d.log || [];
      const kepala = A.kepala("SIPINTAS · Skripsi", "Log bimbingan skripsi",
        "Catat setiap bimbingan dengan dosen pembimbing skripsi. Dosen pembimbing membaca dan menanggapi catatan Anda.");
      if (!t) {
        return A.tampil(kepala, h("div", { class: "card" }, h("h2", { text: "Data skripsi belum ada" }),
          h("p", { class: "muted", text: "Skripsi Anda belum tercatat di SIPINTAS. Log bimbingan dapat diisi setelah admin skripsi mencatat skripsi Anda dan menetapkan dosen pembimbing (DPS). Hubungi admin skripsi bila sudah memiliki DPS." })));
      }
      const terakhir = log.find((b) => b.progres !== null && b.progres !== undefined);
      const info = h("div", { class: "card" }, h("h2", { text: "Skripsi saya" }),
        h("dl", { class: "kv" },
          h("dt", { text: "Judul" }), h("dd", { text: t.judul || "—" }),
          h("dt", { text: "Status" }), h("dd", null, h("span", { class: "badge " + (t.status === "selesai" ? "ok" : t.status === "batal" ? "dim" : "info"), text: STATUS[t.status] || t.status })),
          h("dt", { text: "Dosen pembimbing" }), h("dd", null, (t.pembimbing || []).length
            ? t.pembimbing.map((p) => h("div", { text: `${p.urutan === 1 ? "DPS utama" : "Pendamping"}: ${p.nama}` })) : h("span", { class: "badge warn", text: "Belum ditetapkan" })),
          h("dt", { text: "Jumlah bimbingan" }), h("dd", { text: String(log.length) }),
          h("dt", { text: "Progres terakhir" }), h("dd", null, barProgres(h, terakhir ? terakhir.progres : null))));
      const form = t.boleh_catat ? formCatat(t) : h("div", { class: "card" }, h("h2", { text: "Catat bimbingan" }),
        h("div", { class: "notice info", text: (t.pembimbing || []).length
          ? "Skripsi sudah selesai/batal — log bimbingan hanya dapat dilihat."
          : "Log bimbingan dapat diisi setelah dosen pembimbing skripsi (DPS) ditetapkan oleh admin/Kaprodi." }));
      A.tampil(kepala,
        h("div", { class: "grid grid-cols-2" }, info, form),
        h("h2", { style: { margin: "22px 0 10px" }, text: "Riwayat bimbingan" }),
        log.length ? log.map(kartuEntri) : h("div", { class: "empty" }, h("p", { class: "muted", text: "Belum ada catatan bimbingan." })));
    }

    function formCatat(t) {
      const hariIni = new Date(Date.now() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 10);
      const fKe = h("input", { class: "input", type: "number", min: 1, max: 500, value: t.ke_berikut, "aria-label": "Bimbingan ke-" });
      const fTgl = h("input", { class: "input", type: "date", value: hariIni, max: hariIni, "aria-label": "Tanggal bimbingan" });
      const fTopik = h("input", { class: "input", maxlength: 300, placeholder: "mis. Revisi bab 3 — metode pengolahan data", "aria-label": "Topik bimbingan" });
      const fCat = h("textarea", { class: "input", rows: 4, maxlength: 4000, placeholder: "Apa yang dibahas, arahan dosen, dan rencana tindak lanjut…", "aria-label": "Catatan bimbingan" });
      const fLink = h("input", { class: "input", type: "url", placeholder: "opsional — foto/notulen/dokumen di Google Drive", "aria-label": "Tautan dokumentasi" });
      const fPr = h("input", { class: "input", type: "number", min: 0, max: 100, step: 1, placeholder: "0–100", "aria-label": "Progres skripsi (%)" });
      const btn = h("button", { class: "btn btn-primary", type: "button", text: "Kirim catatan bimbingan", on: { click: kirim } });
      async function kirim() {
        if (!fKe.value) return A.toast("Isi bimbingan ke-.", "bad");
        if (!fTgl.value) return A.toast("Tanggal bimbingan wajib diisi.", "bad");
        if (!fTopik.value.trim()) return A.toast("Topik bimbingan wajib diisi.", "bad");
        if (fPr.value !== "" && !(Number(fPr.value) >= 0 && Number(fPr.value) <= 100)) return A.toast("Progres harus 0–100%.", "bad");
        if (fLink.value.trim() && !A.httpOk(fLink.value)) return A.toast("Tautan dokumentasi harus diawali http:// atau https://.", "bad");
        const ok = await A.dialog({ title: `Kirim catatan bimbingan ke-${fKe.value}?`,
          body: "Setelah dikirim, catatan tidak dapat Anda ubah atau hapus. Bila ada kekeliruan, minta dosen pembimbing memperbaikinya.", ok: "Kirim" });
        if (!ok) return;
        btn.disabled = true;
        try {
          d = await A.rpc("bimbingan_catat", { p_data: { ke: fKe.value, tanggal: fTgl.value, topik: fTopik.value, catatan: fCat.value, link: fLink.value.trim(), progres: fPr.value } });
          A.toast("Catatan bimbingan terkirim ke dosen pembimbing.", "ok");
          gambar();
        } catch (e) { A.toast(A.pesanError(e), "bad"); btn.disabled = false; }
      }
      return h("div", { class: "card" }, h("h2", { text: "Catat bimbingan" }),
        h("div", { class: "form-grid" },
          h("div", { class: "field" }, h("label", { text: "Bimbingan ke-" }), fKe),
          h("div", { class: "field" }, h("label", { text: "Tanggal" }), fTgl),
          h("div", { class: "field span-all" }, h("label", { text: "Topik" }), fTopik),
          h("div", { class: "field span-all" }, h("label", { text: "Catatan" }), fCat),
          h("div", { class: "field" }, h("label", { text: "Tautan dokumentasi (opsional)" }), fLink),
          h("div", { class: "field" }, h("label", { text: "Progres skripsi (%)" }), fPr)),
        h("p", { class: "muted small", style: { margin: "10px 0" }, text: "Catatan yang sudah dikirim tidak dapat diubah atau dihapus oleh mahasiswa." }),
        h("div", { class: "actions end" }, btn));
    }

    function kartuEntri(b) {
      return h("article", { class: "card entri-bimbingan" + (b.tanggapan.length ? "" : " belum") },
        h("div", { class: "entri-kepala" },
          h("div", null, h("span", { class: "badge info", text: `Bimbingan ke-${b.ke}` }), " ", h("b", { text: A.tgl(b.tanggal) })),
          barProgres(h, b.progres)),
        h("h3", { text: b.topik }),
        b.catatan ? h("p", { class: "pre", text: b.catatan }) : null,
        h("p", { class: "muted small" }, `Dikirim ${A.tglJam(b.created_at)}`,
          b.diubah_dosen_at ? ` · diperbaiki ${b.diubah_oleh || "dosen pembimbing"} ${A.tglJam(b.diubah_dosen_at)}` : "",
          b.link ? [" · ", h("a", { href: b.link, target: "_blank", rel: "noopener noreferrer", text: "Dokumentasi ↗" })] : null),
        h("div", { class: "tanggapan" },
          b.tanggapan.length ? b.tanggapan.map((c) => h("div", { class: "tanggapan-item" },
            h("div", { class: "split" }, h("b", { class: "small", text: c.dosen }), h("span", { class: "muted small", text: A.tglJam(c.created_at) })),
            h("p", { class: "pre", text: c.isi })))
            : h("p", { class: "muted small", text: "Menunggu tanggapan dosen pembimbing." })));
    }
  }

  window.HubModul.skripsi = { tampilkan };
})();
