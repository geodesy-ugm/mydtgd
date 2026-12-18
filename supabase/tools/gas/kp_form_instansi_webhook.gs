/**
 * SIPINTAS KP — kirim respons Google Form "Form Penilaian oleh Instansi Kerja Praktik" ke Supabase.
 *
 * Pasang di spreadsheet RESPONS form (Extensions → Apps Script), lalu:
 *   1. Project Settings → Script properties: tambahkan
 *        SUPABASE_URL  = https://gijdcrfrdhohenujudgc.supabase.co
 *        SUPABASE_KEY  = sb_publishable_…            (publishable key; BUKAN secret/service_role)
 *        KP_TOKEN      = kp_…                        (dari SIPINTAS → KP → Admin → Google Form → "Buat token")
 *   2. Triggers → Add trigger → kirimRespon · From spreadsheet · On form submit.
 *   3. (Sekali) jalankan kirimSemua() untuk mengirim respons lama. Respons ganda otomatis dilewati.
 * Supabase: Data API → Exposed schemas harus memuat `gerbang`.
 * Token hanya bisa menambah respons (tidak bisa membaca apa pun). Bila bocor, buat token baru di SIPINTAS.
 */
const KOLOM = {
  waktu: 'Timestamp', email: 'Email Address', nama: 'Nama Mahasiswa', nim: 'NIM',
  pelaksanaan: 'Pelaksanaan Kerja Praktik', nama_penilai: 'Nama Pembimbing Instansi',
  judul_laporan: 'Judul Laporan Kerja Praktik', keterampilan_khusus: 'Keterampilan khusus/kajian',
  saran: 'Saran untuk mahasiswa',
};

function kirimRespon(e) {
  const nilai = e.namedValues;                                   // { "Judul kolom": ["isi"] }
  const ambil = (h) => { const k = Object.keys(nilai).find((x) => x.trim() === h); return k ? String(nilai[k][0]).trim() : ''; };
  const o = bangun_(ambil, Object.keys(nilai).filter((h) => h.trim().startsWith('Materi Penilaian')).map((h) => String(nilai[h][0])));
  const ts = e.range.getSheet().getRange(e.range.getRow(), 1).getValue();   // waktu asli (Date) → ISO, bebas format lokal
  if (ts instanceof Date) o.waktu = ts.toISOString();
  kirim_(o);
}

function kirimSemua() {
  const sh = SpreadsheetApp.getActiveSpreadsheet().getSheets()[0];
  const data = sh.getDataRange().getDisplayValues();
  const waktu = sh.getRange(1, 1, data.length, 1).getValues();
  const hdr = data[0].map((h) => h.trim());
  const iSkor = hdr.map((h, i) => (h.startsWith('Materi Penilaian') ? i : -1)).filter((i) => i >= 0);
  data.slice(1).forEach((r, j) => {
    if (!r[hdr.indexOf('NIM')]) return;
    const ambil = (h) => (hdr.indexOf(h) >= 0 ? r[hdr.indexOf(h)] : '');
    const o = bangun_(ambil, iSkor.map((i) => r[i]));
    if (waktu[j + 1][0] instanceof Date) o.waktu = waktu[j + 1][0].toISOString();
    kirim_(o);
  });
}

function bangun_(ambil, skor) {
  const o = { skor: skor };
  Object.keys(KOLOM).forEach((k) => { o[k] = ambil(KOLOM[k]); });
  return o;
}

function kirim_(respon) {
  const p = PropertiesService.getScriptProperties();
  const res = UrlFetchApp.fetch(p.getProperty('SUPABASE_URL') + '/rest/v1/rpc/kp_respon_instansi', {
    method: 'post', contentType: 'application/json', muteHttpExceptions: true,
    headers: { apikey: p.getProperty('SUPABASE_KEY'), 'Content-Profile': 'gerbang' },
    payload: JSON.stringify({ p_token: p.getProperty('KP_TOKEN'), p_respon: respon }),
  });
  if (res.getResponseCode() >= 300) throw new Error('SIPINTAS menolak respons NIM ' + respon.nim + ': ' + res.getContentText());
  console.log(respon.nim, res.getContentText());
}
