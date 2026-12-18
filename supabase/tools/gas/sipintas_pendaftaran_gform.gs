/**
 * SIPINTAS — kirim respons Google Form pendaftaran seminar (proposal / seminar akhir) ke kotak masuk SIPINTAS.
 *
 * Pasang di spreadsheet respons form (Extensions → Apps Script) — skripsi: di MASING-MASING form (proposal & pendadaran);
 * tesis: cukup SATU form (kolom "Daftar Seminar" = Proposal Tesis / Tesis menentukan tahap, pakai TAHAP = otomatis). Lalu:
 *   1. Project Settings → Script properties:
 *        SUPABASE_URL   = https://gijdcrfrdhohenujudgc.supabase.co
 *        SUPABASE_KEY   = sb_publishable_…        (publishable key; BUKAN secret/service_role)
 *        SIPINTAS_TOKEN = ta_…                    (SIPINTAS → Skripsi/Tesis → Admin → Pendaftaran seminar → "Buat token")
 *        TAHAP          = proposal                (atau: akhir — form seminar akhir/pendadaran;
 *                                                  atau: otomatis — satu form, tahap dari kolom "Daftar Seminar")
 *        JENIS          = skripsi                 (opsional; default skripsi. Untuk tesis: tesis)
 *   2. Triggers → Add trigger → kirimRespon · From spreadsheet · On form submit.
 *   3. Sekali saja: ubah tanggal di kirimSejak() lalu jalankan untuk respons yang sudah ada.
 *      Respons yang sudah pernah masuk otomatis dilewati (NIM + timestamp), jadi aman diulang.
 * Supabase: Data API → Exposed schemas harus memuat `gerbang`.
 * Token hanya bisa MENAMBAH respons ke kotak masuk (tidak bisa membaca apa pun). Bila bocor, buat token baru di SIPINTAS.
 * Berkas (proposal, draf skripsi, ijazah, KRS, dll.) tetap di Drive; yang dikirim hanya data inti + tautan berkas.
 */

function kirimSejak() {
  kirimSemua_(new Date('2026-11-01T00:00:00+07:00'));   // ← ubah sesuai kebutuhan
}

/** Trigger "On form submit". */
function kirimRespon(e) {
  const sh = e.range.getSheet();
  const hdr = sh.getRange(1, 1, 1, sh.getLastColumn()).getDisplayValues()[0];
  const tampil = sh.getRange(e.range.getRow(), 1, 1, hdr.length).getDisplayValues()[0];
  const ts = sh.getRange(e.range.getRow(), 1).getValue();
  const o = bangun_(hdr, tampil, ts);
  if (!o.tahap) { console.log('Dilewati: kolom Daftar Seminar kosong/tidak dikenal', o.nim); return; }
  kirim_(o);
}

function kirimSemua_(sejak) {
  const sh = lembarRespons_();
  const data = sh.getDataRange().getDisplayValues();
  const waktu = sh.getRange(1, 1, data.length, 1).getValues();
  const hdr = data[0];
  let n = 0;
  for (let j = 1; j < data.length; j++) {
    const ts = waktu[j][0];
    if (!(ts instanceof Date) || (sejak && ts < sejak)) continue;
    const o = bangun_(hdr, data[j], ts);
    if (!o.nim || !o.tahap) continue;
    kirim_(o); n++;
    if (n % 40 === 0) Utilities.sleep(500);
  }
  console.log('Terkirim', n, 'respons');
}

function lembarRespons_() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  return ss.getSheets().find((s) => s.getFormUrl && s.getFormUrl()) || ss.getSheets()[0];
}

/** "Proposal Tesis" → proposal; "Tesis" / "Seminar Tesis" / "Pendadaran" → akhir; kosong → null (dilewati). */
function tahapDari_(v) {
  const x = String(v || '').toLowerCase();
  if (!x) return null;
  if (/proposal/.test(x)) return 'proposal';
  return /tesis|skripsi|akhir|hasil|pendadaran|disertasi/.test(x) ? 'akhir' : null;
}

/** Petakan kolom form (judul kolom) → data inti. Sama dengan pemetaan di halaman admin SIPINTAS. */
function bangun_(hdr, r, ts) {
  const k = hdr.map((c) => String(c || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim());
  const idx = (uji) => k.findIndex((x, i) => x && uji(x, i));
  const ambil = (i) => (i >= 0 ? String(r[i] || '').trim() : '');
  const prop = (PropertiesService.getScriptProperties().getProperty('TAHAP') || 'proposal').trim().toLowerCase();
  const iDaftar = idx((x) => /^daftar (seminar|ujian)|^jenis (seminar|ujian)/.test(x));
  const tahap = prop === 'otomatis' ? tahapDari_(ambil(iDaftar)) : prop;
  const iJudulUmum = idx((x) => /^judul/.test(x) && !/artikel|publikasi/.test(x));
  const iJudulTahap = tahap === 'proposal' ? idx((x) => /^judul proposal/.test(x)) : idx((x) => /^judul (tesis|skripsi|disertasi)\b/.test(x));
  let iEmail = idx((x) => /^(email|e mail|alamat email)\b/.test(x) && /ugm/.test(x));
  if (iEmail < 0) iEmail = idx((x) => /^(email|e mail|alamat email)\b/.test(x));
  let iPb = idx((x) => /pembimbing/.test(x) && /utama/.test(x));
  const iPbLama = idx((x) => /^dosen pembimbing skripsi$/.test(x));
  if (iPb < 0) iPb = iPbLama;
  if (iPb < 0) iPb = idx((x) => /^(dosen )?pembimbing( skripsi| tesis)?$|^pembimbing ?1$|^dosen_?pembimbing/.test(x) && !/akademik|pendamping/.test(x));
  const lab = ambil(idx((x) => /afiliasi|laboratorium|kbk/.test(x)));
  // tesis (form 18 Des, kolom L-S): Jalur Mahasiswa + Jalur/Status/Nama Jurnal-Konferensi Publikasi 1 & 2 + Judul Artikel Naskah 2
  const iArtikel2 = idx((x) => /^judul artikel/.test(x) && /\b2$|publikasi ?2$/.test(x));
  const iArtikel1 = idx((x, i) => /^judul artikel|naskah publikasi/.test(x) && i !== iArtikel2);
  const pub = {};
  [1, 2].forEach((ke) => {
    pub['jalur_publikasi' + ke] = ambil(idx((x) => new RegExp('^jalur publikasi ?' + ke + '\\b').test(x)));
    pub['status_publikasi' + ke] = ambil(idx((x) => new RegExp('^status publikasi ?' + ke + '\\b').test(x)));
    pub['nama_publikasi' + ke] = ambil(idx((x) => /^nama (jurnal|konferensi|publikasi|venue)/.test(x) && new RegExp('(^|\\D)' + ke + '$').test(x)));
  });
  const ket = ambil(idx((x) => /^keterangan/.test(x)));
  return {
    tahap: tahap,
    waktu: ts instanceof Date ? ts.toISOString() : String(ts),
    nim: ambil(idx((x) => /^nim\b/.test(x))),
    nama: ambil(idx((x) => /^nama\b/.test(x) && !/dosen|pembimbing|jurnal|konferensi|publikasi|venue/.test(x))),
    email: ambil(iEmail),
    judul: prop === 'otomatis' ? (ambil(iJudulTahap) || ambil(iJudulUmum)) : ambil(idx((x) => /^judul/.test(x))),
    judul_artikel: tahap === 'akhir' ? ambil(iArtikel1) : '',
    judul_artikel2: tahap === 'akhir' ? ambil(iArtikel2) : '',
    jalur_mahasiswa: ambil(idx((x) => /^jalur mahasiswa|^jalur program|^program( studi| magister)?$/.test(x))),
    jalur_publikasi1: pub.jalur_publikasi1, status_publikasi1: pub.status_publikasi1, nama_publikasi1: pub.nama_publikasi1,
    jalur_publikasi2: pub.jalur_publikasi2, status_publikasi2: pub.status_publikasi2, nama_publikasi2: pub.nama_publikasi2,
    judul_en: ambil(idx((x) => /^title\b/.test(x))),
    pembimbing: ambil(iPb) || ambil(iPbLama),
    pembimbing2: ambil(idx((x) => /pendamping/.test(x))),
    link_berkas: tahap === 'proposal' ? ambil(idx((x) => /proposal/.test(x) && /pdf/.test(x))) : ambil(idx((x) => /^draf skripsi|^naskah/.test(x))),
    link_berkas2: tahap === 'proposal' ? ambil(idx((x) => /proposal/.test(x) && /word/.test(x))) : ambil(idx((x) => /^halaman judul/.test(x))),
    keterangan: [lab ? 'Lab/KBK: ' + lab : '', ket].filter(String).join(' · '),
  };
}

function kirim_(respon) {
  const p = PropertiesService.getScriptProperties();
  const res = UrlFetchApp.fetch(p.getProperty('SUPABASE_URL') + '/rest/v1/rpc/ta_pendaftaran', {
    method: 'post', contentType: 'application/json', muteHttpExceptions: true,
    headers: { apikey: p.getProperty('SUPABASE_KEY'), 'Content-Profile': 'gerbang' },
    payload: JSON.stringify({
      p_token: p.getProperty('SIPINTAS_TOKEN'), p_jenis: (p.getProperty('JENIS') || 'skripsi').trim(),
      p_tahap: respon.tahap, p_respon: respon,
    }),
  });
  if (res.getResponseCode() >= 300) throw new Error('SIPINTAS menolak respons NIM ' + respon.nim + ': ' + res.getContentText());
  console.log(respon.nim, res.getContentText());
}
