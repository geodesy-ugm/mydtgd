/* SIPINTAS v2 — pembuatan dokumen Word dari template.
   Nama tanpa folder → skripsi/<nama>; dengan folder (mis. "tesis/2_BA_Proposal_Tesis.docx") → dipakai apa adanya. */
(function () {
  "use strict";
  const BULAN = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];
  const HARI = ["Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"];

  function tglIndo(d) {
    if (!d) return "";
    const x = typeof d === "string" ? new Date(d + (d.length === 10 ? "T00:00:00" : "")) : d;
    return `${x.getDate()} ${BULAN[x.getMonth()]} ${x.getFullYear()}`;
  }
  function hariIndo(d) {
    if (!d) return "";
    const x = new Date(d + "T00:00:00");
    return HARI[x.getDay()];
  }
  /** Tanggal + n bulan; tahun ikut bergeser (10 Des 2026 + 1 → 10 Jan 2027) dan tanggal dipotong ke akhir bulan
      (31 Jan + 1 → 28/29 Feb, bukan 3 Mar). Menerima "YYYY-MM-DD", timestamp ISO, atau objek Date. */
  function tambahBulan(d, n) {
    if (!d) return "";
    let y, m, t;
    if (d instanceof Date) { y = d.getFullYear(); m = d.getMonth(); t = d.getDate(); }
    else {
      const a = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(d));
      if (!a) return "";
      y = +a[1]; m = +a[2] - 1; t = +a[3];
    }
    const akhir = new Date(y, m + n + 1, 0).getDate();   // hari terakhir bulan tujuan
    return tglIndo(new Date(y, m + n, Math.min(t, akhir)));
  }
  // pembulatan setengah-ke-atas (80,475 → 80,48), sama dengan spreadsheet
  const f2 = (v) => (v === null || v === undefined || v === "" || isNaN(v)) ? "" : Number(Math.round(Number(Number(v) + "e2")) + "e-2").toFixed(2);

  async function buat(template, data, namaFile) {
    if (!window.PizZip || !window.docxtemplater) throw new Error("Pustaka dokumen belum dimuat.");
    const jalur = (template.includes("/") ? template : "skripsi/" + template).split("/").map(encodeURIComponent).join("/");
    const res = await fetch(jalur);
    if (!res.ok) throw new Error("Template " + template + " tidak ditemukan.");
    const zip = new window.PizZip(await res.arrayBuffer());
    const doc = new window.docxtemplater(zip, { paragraphLoop: true, linebreaks: true, nullGetter: () => "" });
    doc.render(data);
    const blob = doc.getZip().generate({
      type: "blob",
      mimeType: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = namaFile.replace(/[\\/:*?"<>|]+/g, "_") + ".docx";
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
  }

  window.SipintasDokumen = { buat, tglIndo, hariIndo, tambahBulan, f2, BULAN };
})();
