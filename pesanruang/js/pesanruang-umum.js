/* ==========================================================================
   Pesan Ruang v2 — utilitas bersama (index.html & list.html)
   Data diambil lewat RPC schema `pesanruang` (Supabase MyDTGD). Tanpa login pun agenda bisa dibaca
   (RPC agenda/referensi/rincian terbuka untuk anon, tanpa email pemesan & CC).
   Semua teks dari database di-escape sebelum masuk ke HTML.
   ========================================================================== */
(function () {
  "use strict";
  const BULAN = ["Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"];
  const HARI = ["Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"];
  const PALET = ["#1b5fd1", "#15803d", "#b7791f", "#c53030", "#6b46c1", "#0f766e", "#be185d", "#475569", "#1e40af",
                 "#0e7490", "#c2410c", "#4f46e5", "#9d174d", "#115e59", "#a16207"];
  const API_LIBUR = "https://raw.githubusercontent.com/guangrei/APIHariLibur_V2/main/calendar.min.json";

  const esc = (s) => String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const pad = (n) => String(n).padStart(2, "0");
  const iso = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  const dariIso = (s) => { const [y, m, d] = String(s).slice(0, 10).split("-").map(Number); return new Date(y, m - 1, d); };
  const tambahHari = (d, n) => { const x = new Date(d); x.setDate(x.getDate() + n); return x; };
  const seninDari = (d) => { const x = new Date(d.getFullYear(), d.getMonth(), d.getDate()); const w = x.getDay(); return tambahHari(x, w === 0 ? -6 : 1 - w); };
  const bulanKey = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}`;
  const tglPanjang = (d) => `${HARI[d.getDay()]}, ${d.getDate()} ${BULAN[d.getMonth()]} ${d.getFullYear()}`;
  const tglPendek = (d) => `${d.getDate()} ${BULAN[d.getMonth()].slice(0, 3)} ${d.getFullYear()}`;
  const menit = (j) => { const [h, m] = String(j).split(":").map(Number); return h * 60 + m; };

  function warna(item) {
    const s = String(item.grup_id || item.seri_id || item.id);
    let h = 0;
    for (let i = 0; i < s.length; i++) h = s.charCodeAt(i) + ((h << 5) - h);
    return PALET[Math.abs(h) % PALET.length];
  }

  function pesanError(e) {
    const m = (e && (e.message || e.details || e.hint)) || String(e);
    if (/JWT|session|refresh token/i.test(m)) return "Sesi Anda berakhir. Silakan masuk kembali dari portal MyDTGD.";
    if (/Failed to fetch|NetworkError|Load failed/i.test(m)) return "Tidak dapat terhubung ke server. Periksa koneksi internet Anda.";
    if (/schema must be one of|Invalid schema/i.test(m)) return "Schema pesanruang belum diaktifkan di Data API Supabase (Exposed schemas).";
    return m;
  }

  async function rpc(nama, args) {
    if (!window.MyDTGD || !MyDTGD.db) throw new Error("Modul MyDTGD tidak termuat. Periksa koneksi lalu muat ulang.");
    const { data, error } = await MyDTGD.db.schema("pesanruang").rpc(nama, args || {});
    if (error) throw error;
    return data;
  }

  /** Simpanan agenda per bulan ("YYYY-MM" → array baris). */
  const Agenda = {
    bulan: new Map(),
    async muat(daftarBulan, paksa) {
      const perlu = [...new Set(daftarBulan)].filter((k) => paksa || !this.bulan.has(k));
      await Promise.all(perlu.map(async (k) => {
        const [y, m] = k.split("-").map(Number);
        const rows = await rpc("agenda", { p_dari: `${k}-01`, p_sampai: iso(new Date(y, m, 0)) });
        this.bulan.set(k, rows || []);
      }));
      return perlu.length;
    },
    async muatUlangSemua() {
      const k = [...this.bulan.keys()];
      this.bulan.clear();
      if (k.length) await this.muat(k, true);
    },
    semua() { return [].concat(...this.bulan.values()); },
    tanggal(isoTgl) { return (this.bulan.get(String(isoTgl).slice(0, 7)) || []).filter((x) => x.tanggal === isoTgl); },
    rentang(dari, sampai) {
      const a = iso(dari), b = iso(sampai);
      return this.semua().filter((x) => x.tanggal >= a && x.tanggal <= b);
    },
  };

  let liburCache = null;
  async function libur() {
    if (liburCache) return liburCache;
    try {
      const r = await fetch(API_LIBUR, { cache: "force-cache" });
      liburCache = r.ok ? await r.json() : {};
    } catch (_) { liburCache = {}; }
    return liburCache;
  }
  function namaLibur(data, isoTgl) {
    const x = data && data[isoTgl];
    if (!x || !(x.holiday === true || x.summary)) return null;
    return Array.isArray(x.summary) ? x.summary[0] : (x.summary || "Hari libur");
  }

  /** ["III.1","III.2",…,"III.7"] → "III.1–III.7"; tiga atau lebih nomor berurutan dengan awalan sama diringkas. */
  function ringkasRuang(daftar) {
    const out = [];
    let blok = null;
    const tutup = () => { if (!blok) return; const n = blok.akhir - blok.awal;
      out.push(n >= 2 ? `${blok.kodeAwal}–${blok.kodeAkhir}` : n === 1 ? `${blok.kodeAwal}, ${blok.kodeAkhir}` : blok.kodeAwal); };
    (daftar || []).forEach((k) => {
      const m = /^(.*?)(\d+)$/.exec(k);
      if (m && blok && blok.pref === m[1] && Number(m[2]) === blok.akhir + 1) { blok.akhir++; blok.kodeAkhir = k; return; }
      tutup();
      blok = m ? { pref: m[1], awal: Number(m[2]), akhir: Number(m[2]), kodeAwal: k, kodeAkhir: k } : { pref: null, awal: 0, akhir: 0, kodeAwal: k, kodeAkhir: k };
    });
    tutup();
    return out.join(", ");
  }
  const urutRuang = (a, b) => String(a).localeCompare(String(b), "id", { numeric: true });

  /** Satukan agenda yang SAMA di beberapa ruang (tanggal, jam mulai–selesai & nama acara sama) menjadi satu baris.
   *  Setiap hasil: baris pertama + `ruang_list` (urut) + `ruang_teks` ("III.1–III.7") + `items` (baris aslinya). */
  function gabung(rows, urutan) {
    const peta = new Map(), hasil = [];
    const posisi = (k) => (urutan && urutan.has(k) ? urutan.get(k) : 999);
    rows.forEach((x) => {
      const kunci = `${x.tanggal}|${x.mulai}|${x.selesai}|${String(x.acara || "").trim().toLowerCase()}`;
      let g = peta.get(kunci);
      if (!g) { g = { ...x, items: [] }; peta.set(kunci, g); hasil.push(g); }
      g.items.push(x);
    });
    hasil.forEach((g) => {
      g.ruang_list = [...new Set(g.items.map((x) => x.ruang))].sort((a, b) => posisi(a) - posisi(b) || urutRuang(a, b));
      g.ruang_teks = ringkasRuang(g.ruang_list);
      g.peserta = g.items.some((x) => x.peserta != null) ? g.items.reduce((n, x) => n + (Number(x.peserta) || 0), 0) : null;
      g.saya = g.items.some((x) => x.saya); g.diundang = g.items.some((x) => x.diundang);
      g.ruang = g.ruang_list[0];
    });
    return hasil;
  }

  /** Tabel list agenda (dipakai modal & halaman TV). Agenda yang sama di beberapa ruang tampil SATU baris.
   *  opsi: kosong (teks), sorot (Date "sekarang" untuk menandai yang berlangsung), urutan (Map kode→urutan ruang). */
  function htmlList(rows, opsi = {}) {
    const urut = gabung(rows, opsi.urutan).sort((a, b) => (a.tanggal + a.mulai).localeCompare(b.tanggal + b.mulai) || urutRuang(a.ruang, b.ruang));
    const kosong = `<tr><td colspan="5" class="kosong">${esc(opsi.kosong || "Tidak ada agenda.")}</td></tr>`;
    const now = opsi.sorot, tNow = now ? iso(now) : "", mNow = now ? now.getHours() * 60 + now.getMinutes() : 0;
    return `<table class="list-table">
      <thead><tr><th style="width:15%">Hari/Tgl</th><th style="width:14%">Waktu</th><th style="text-align:left">Agenda Acara</th>
      <th style="width:14%">Ruang</th><th style="width:10%">Peserta</th></tr></thead>
      <tbody>${urut.length ? urut.map((x) => {
        const d = dariIso(x.tanggal);
        const jalan = now && x.tanggal === tNow && menit(x.mulai) <= mNow && mNow < menit(x.selesai);
        const banyak = x.ruang_list.length > 1;
        return `<tr${jalan ? ' class="berlangsung"' : ""}>
          <td style="text-align:center"><div class="l-hari">${HARI[d.getDay()]}</div><div class="l-tgl">${pad(d.getDate())}/${pad(d.getMonth() + 1)}</div></td>
          <td style="text-align:center"><span class="l-jam">${esc(x.mulai)} – ${esc(x.selesai)}</span></td>
          <td><div class="l-acara">${esc(x.acara)}</div><div class="l-pic">PIC: ${esc(x.pic)}</div></td>
          <td style="text-align:center"><span class="l-ruang${banyak ? " banyak" : ""}" title="${esc(x.ruang_list.join(", "))}">${esc(x.ruang_teks)}</span>${banyak ? `<div class="l-jml-ruang">${x.ruang_list.length} ruang</div>` : ""}</td>
          <td style="text-align:center;color:var(--ink-500);font-style:italic">${x.peserta != null ? esc(x.peserta) : "-"}</td></tr>`;
      }).join("") : kosong}</tbody></table>`;
  }

  window.PR = { BULAN, HARI, esc, pad, iso, dariIso, tambahHari, seninDari, bulanKey, tglPanjang, tglPendek, menit, warna,
                pesanError, rpc, Agenda, libur, namaLibur, htmlList, gabung, ringkasRuang };
})();
