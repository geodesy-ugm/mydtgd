/**
 * ============================================================================
 *  MyDTGD Auth — sinkron akses Dashboard Eksekutif SIPINTAS (tambahan v1.0.3)
 * ============================================================================
 *  Tambahkan file ini ke PROJECT GAS "MyDTGD Auth" yang sama (File → + → Script,
 *  nama "MyDTGD_Eksekutif"). File ini memakai CFG, readTable_, norm_ dan getProp_
 *  dari MyDTGD_Auth.gs.
 *
 *  ATURAN DI SPREADSHEET "Autentifikasi MyDTGD" → tab Akses (satu baris per pejabat):
 *    email                 | aplikasi  | level    | peran_khusus           | berlaku_sampai | catatan
 *    triasaditya@ugm.ac.id | eksekutif | pengguna | Ketua Departemen       | 31/12/2026     | …
 *  - aplikasi = "eksekutif"; level = "pengguna" (level "cabut" = tidak diberi akses).
 *  - peran_khusus = jabatan (tampil di dashboard). Bila kosong dipakai kolom catatan.
 *  - berlaku_sampai = akhir masa jabatan (opsional). Setelah tanggal itu akses otomatis
 *    berhenti di database, walau baris belum dihapus.
 *  - Superadmin (baris * | superadmin) otomatis bisa membuka dashboard; tidak perlu baris eksekutif.
 *  - Tidak perlu baris "eksekutif" di tab Aplikasi: dashboard dibuka dari kartu SIPINTAS
 *    (Beranda → tab Dashboard Eksekutif). Fungsi ini membaca tab Akses apa adanya.
 *
 *  SCRIPT PROPERTIES tambahan (Project Settings → Script properties):
 *    SUPABASE_URL  = https://gijdcrfrdhohenujudgc.supabase.co
 *    SUPABASE_KEY  = sb_publishable_…   (publishable key — BUKAN secret/service_role)
 *    EKS_TOKEN     = eks_…              (SIPINTAS → Beranda → Dashboard Eksekutif → Pengaturan akses → Buat token)
 *
 *  PERSIAPAN SEKALI JALAN (dari editor):
 *    1. Isi Script properties di atas.
 *    2. Jalankan pasangPemicuEksekutif()  → sinkron otomatis setiap tab Akses disunting
 *       + sekali sehari (03.00 WIB) sebagai cadangan.
 *    3. Jalankan sinkronEksekutif() sekali, lihat hasilnya di Execution log.
 *  Token hanya bisa MENGGANTI daftar pejabat (tidak bisa membaca data apa pun). Bila bocor,
 *  buat token baru di SIPINTAS lalu perbarui EKS_TOKEN.
 * ============================================================================
 */

var EKS_APLIKASI = 'eksekutif';

/** Kirim daftar pejabat (tab Akses, aplikasi = eksekutif) ke SIPINTAS. */
function sinkronEksekutif() {
  var ss = SpreadsheetApp.openById(getProp_('SPREADSHEET_ID'));
  var tz = ss.getSpreadsheetTimeZone() || 'Asia/Jakarta';
  var rows = readTable_(ss.getSheetByName(CFG.TAB_ACCESS));
  var daftar = [];
  rows.forEach(function (r) {
    if (norm_(r.aplikasi).replace(/\s+/g, '') !== EKS_APLIKASI) return;
    if (norm_(r.level) === 'cabut') return;
    var email = norm_(r.email);
    if (!email) return;
    var tgl = null;
    if (r.berlaku_sampai instanceof Date && !isNaN(r.berlaku_sampai.getTime())) {
      tgl = Utilities.formatDate(r.berlaku_sampai, tz, 'yyyy-MM-dd');
    } else if (String(r.berlaku_sampai || '').trim()) {
      tgl = tanggalIso_(String(r.berlaku_sampai).trim());
    }
    daftar.push({
      email: email,
      jabatan: String(r.peran_khusus || r.catatan || '').trim().slice(0, 200),
      berlaku_sampai: tgl
    });
  });

  var res = UrlFetchApp.fetch(propEks_('SUPABASE_URL').replace(/\/+$/, '') + '/rest/v1/rpc/eks_sinkron', {
    method: 'post', contentType: 'application/json', muteHttpExceptions: true,
    headers: { apikey: propEks_('SUPABASE_KEY'), 'Content-Profile': 'gerbang' },
    payload: JSON.stringify({ p_token: propEks_('EKS_TOKEN'), p_daftar: daftar })
  });
  var teks = res.getContentText();
  if (res.getResponseCode() >= 300) throw new Error('SIPINTAS menolak sinkron eksekutif (' + res.getResponseCode() + '): ' + teks);
  var hasil = JSON.parse(teks);
  Logger.log('Sinkron eksekutif: ' + daftar.length + ' baris dikirim → ' + teks);
  if (hasil.tidak_terdaftar && hasil.tidak_terdaftar.length) {
    Logger.log('PERHATIAN: email berikut belum terdaftar/aktif di MyDTGD (tab Dosen dsb.) sehingga belum bisa masuk: ' +
      hasil.tidak_terdaftar.join(', '));
  }
  return hasil;
}

/** Pemicu: sinkron saat tab Akses disunting + harian. Jalankan sekali dari editor. */
function pasangPemicuEksekutif() {
  ScriptApp.getProjectTriggers().forEach(function (t) {
    var f = t.getHandlerFunction();
    if (f === 'pemicuEditEksekutif_' || f === 'sinkronEksekutif') ScriptApp.deleteTrigger(t);
  });
  ScriptApp.newTrigger('pemicuEditEksekutif_').forSpreadsheet(getProp_('SPREADSHEET_ID')).onEdit().create();
  ScriptApp.newTrigger('sinkronEksekutif').timeBased().everyDays(1).atHour(3).inTimezone('Asia/Jakarta').create();
  Logger.log('Pemicu sinkron eksekutif terpasang (saat tab Akses disunting + harian 03.00 WIB).');
}

/** Hanya bereaksi pada suntingan di tab Akses; ditunda sebentar agar beberapa suntingan beruntun terkirim sekali. */
function pemicuEditEksekutif_(e) {
  try {
    if (!e || !e.range || e.range.getSheet().getName() !== CFG.TAB_ACCESS) return;
    var lock = LockService.getScriptLock();
    if (!lock.tryLock(20000)) return;
    try {
      Utilities.sleep(3000);
      sinkronEksekutif();
      CacheService.getScriptCache().remove('apps');
    } finally { lock.releaseLock(); }
  } catch (err) {
    console.error('Sinkron eksekutif gagal: ' + err);
  }
}

/** "31/12/2026", "31-12-2026", "2026-12-31" → "2026-12-31"; selain itu null (dianggap tanpa batas di DB). */
function tanggalIso_(s) {
  var m = s.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/);
  if (m) return m[1] + '-' + ('0' + m[2]).slice(-2) + '-' + ('0' + m[3]).slice(-2);
  m = s.match(/^(\d{1,2})[\/.-](\d{1,2})[\/.-](\d{4})$/);
  if (m) return m[3] + '-' + ('0' + m[2]).slice(-2) + '-' + ('0' + m[1]).slice(-2);
  return null;
}

function propEks_(k) {
  var v = PropertiesService.getScriptProperties().getProperty(k);
  if (!v) throw new Error('Script property ' + k + ' belum diisi (lihat petunjuk di atas MyDTGD_Eksekutif.gs).');
  return v;
}
