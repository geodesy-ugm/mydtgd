/**
 * SIGMA Pengirim — GAS di akun OFFICIAL geodesi@ugm.ac.id (MyDTGD v2.0, 23 Nov 2026)
 * ---------------------------------------------------------------------------------------------
 * Menggantikan "GAS Kirim Broadcast", "GAS Broadcast" (draf Drive), "GAS Database SIGMA (Alumni/Non Alumni)",
 * "Auth SIGMA", dan GAS statistik. Data & antrean kini di Supabase (schema sigma); GAS ini HANYA:
 *   1. mengambil antrean dari Supabase (gerbang.sigma_ambil, bertoken), mengirim dengan MailApp dari akun official,
 *      lalu melapor hasilnya (gerbang.sigma_lapor). Pemicu tiap 10 menit + "Kirim sekarang" dari SIGMA (doPost aksi proses).
 *   2. menyimpan gambar newsletter yang diunggah dari SIGMA ke folder Drive official (doPost aksi unggah) — hanya untuk
 *      pengguna yang lolos pemeriksaan sigma.saya() di Supabase dengan token sesi miliknya.
 *   3. (sekali) mengimpor draf HTML lama dari folder "Broadcast" ke database: imporDrafLama().
 *
 * PASANG (sekali, login sebagai geodesi@ugm.ac.id):
 *   a. script.google.com → New project "SIGMA Pengirim" → tempel file ini.
 *   b. Project Settings → Script Properties:
 *        SUPABASE_URL      https://gijdcrfrdhohenujudgc.supabase.co
 *        SUPABASE_KEY      sb_publishable_…            (publishable key — sama dengan js/mydtgd-auth.js)
 *        SIGMA_TOKEN       sgm_…                       (SIGMA → Kelola → Buat token GAS)
 *        FOLDER_GAMBAR_ID  <ID folder Drive "SIGMA/Gambar Newsletter">   (opsional, untuk unggah gambar)
 *        FOLDER_DRAF_ID    <ID folder Drive "SIGMA/Broadcast (draf lama)"> (opsional, untuk imporDrafLama)
 *   c. Jalankan cekKoneksi() → izinkan akses (Gmail, Drive, layanan eksternal). Hasil: "Koneksi OK".
 *   d. Jalankan pasangPemicu() (pemicu tiap 10 menit).
 *   e. Deploy → New deployment → Web app: Execute as "Me (geodesi@ugm.ac.id)", Who has access "Anyone".
 *      Salin URL …/exec ke SIGMA → Kelola → Pengaturan pengirim → URL web app GAS.
 *   Web app ini tidak memberi data apa pun: "proses" hanya mengirim yang sudah disetujui di database,
 *   "unggah" memeriksa sesi pengguna ke Supabase lebih dulu.
 */
var VERSI = 'sigma-gas-1.0';
var BATAS_DETIK = 270;          // berhenti sebelum batas 6 menit eksekusi GAS
var MAKS_PER_AMBIL = 100;       // penerima per pengambilan (personal: 1 email per penerima)
var LINK_LAMA = 'http://ugm.id/UnsubscribeGeodesi';

function prop_(k, wajib) {
  var v = PropertiesService.getScriptProperties().getProperty(k);
  if (wajib && !v) throw new Error('Script Property ' + k + ' belum diisi.');
  return v;
}

function rpc_(nama, body, profil, bearer) {
  var url = prop_('SUPABASE_URL', true).replace(/\/$/, '') + '/rest/v1/rpc/' + nama;
  var headers = { apikey: prop_('SUPABASE_KEY', true), 'Content-Profile': profil || 'gerbang', 'Accept-Profile': profil || 'gerbang' };
  if (bearer) headers.Authorization = 'Bearer ' + bearer;
  var res = UrlFetchApp.fetch(url, { method: 'post', contentType: 'application/json', headers: headers,
                                     payload: JSON.stringify(body || {}), muteHttpExceptions: true });
  var kode = res.getResponseCode(), teks = res.getContentText();
  if (kode >= 300) {
    var pesan = teks;
    try { pesan = JSON.parse(teks).message || teks; } catch (e) { /* biarkan */ }
    throw new Error('Supabase ' + nama + ' (' + kode + '): ' + String(pesan).slice(0, 300));
  }
  return teks ? JSON.parse(teks) : null;
}

function esc_(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
    return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
  });
}

function isi_(html, nama, tautan) {
  return String(html).split('{{NAMA_PENERIMA}}').join(nama)
                     .split('{{TAUTAN_BERHENTI}}').join(esc_(tautan))
                     .split(LINK_LAMA).join(esc_(tautan));
}

function kirim_(opsi) {
  var o = { to: opsi.to, subject: opsi.subjek, htmlBody: opsi.html, name: opsi.cfg.nama_pengirim,
            body: opsi.subjek + '\n\nBuka email ini dalam tampilan HTML.\nBerhenti berlangganan: ' + opsi.tautan };
  if (opsi.bcc) o.bcc = opsi.bcc;
  if (opsi.cfg.balas_ke) o.replyTo = opsi.cfg.balas_ke;
  MailApp.sendEmail(o);
}

/** Satu putaran: ambil → kirim → lapor, diulang sampai antrean kosong, kuota habis, atau waktu hampir habis. */
function prosesAntrean() {
  var kunci = LockService.getScriptLock();
  if (!kunci.tryLock(5000)) return 'sedang berjalan';
  var mulai = Date.now(), total = 0;
  try {
    var token = prop_('SIGMA_TOKEN', true);
    while ((Date.now() - mulai) / 1000 < BATAS_DETIK) {
      var kuota = MailApp.getRemainingDailyQuota();
      var data = rpc_('sigma_ambil', { p_token: token, p_kuota: kuota, p_maks: MAKS_PER_AMBIL, p_versi: VERSI });
      if (!data || !data.ada) break;
      var b = data.broadcast, cfg = data.pengaturan, pen = data.penerima || [], hasil = [];
      if (b.mode === 'personal') {
        pen.forEach(function (p) {
          if ((Date.now() - mulai) / 1000 > BATAS_DETIK + 40) return;   // sisanya kembali ke antrean otomatis (> 20 menit)
          var tautan = cfg.url_berhenti + '?t=' + p.token;
          try {
            kirim_({ to: p.email, subjek: b.subjek, html: isi_(b.html, esc_(p.nama || 'Bapak/Ibu'), tautan), tautan: tautan, cfg: cfg });
            hasil.push({ id: p.id, ok: true });
          } catch (e) { hasil.push({ id: p.id, ok: false, galat: String(e.message || e).slice(0, 300) }); }
        });
      } else if (b.mode === 'milis') {
        pen.forEach(function (p) {
          try {
            kirim_({ to: p.email, subjek: b.subjek, html: isi_(b.html, 'Bapak/Ibu', cfg.url_berhenti), tautan: cfg.url_berhenti, cfg: cfg });
            hasil.push({ id: p.id, ok: true });
          } catch (e) { hasil.push({ id: p.id, ok: false, galat: String(e.message || e).slice(0, 300) }); }
        });
      } else {                                   // bcc: per ukuran_bcc; bila satu batch ditolak, kirim satu per satu
        var html = isi_(b.html, 'Bapak/Ibu', cfg.url_berhenti), n = cfg.ukuran_bcc || 50;
        for (var i = 0; i < pen.length; i += n) {
          var grup = pen.slice(i, i + n);
          try {
            kirim_({ to: cfg.alamat_to, bcc: grup.map(function (p) { return p.email; }).join(','), subjek: b.subjek, html: html, tautan: cfg.url_berhenti, cfg: cfg });
            grup.forEach(function (p) { hasil.push({ id: p.id, ok: true }); });
          } catch (e) {
            grup.forEach(function (p) {
              try {
                kirim_({ to: cfg.alamat_to, bcc: p.email, subjek: b.subjek, html: html, tautan: cfg.url_berhenti, cfg: cfg });
                hasil.push({ id: p.id, ok: true });
              } catch (e2) { hasil.push({ id: p.id, ok: false, galat: String(e2.message || e2).slice(0, 300) }); }
            });
          }
        }
      }
      rpc_('sigma_lapor', { p_token: token, p_hasil: hasil, p_kuota: MailApp.getRemainingDailyQuota() });
      total += hasil.length;
      if (!hasil.length) break;
    }
  } catch (err) {
    try { rpc_('sigma_lapor', { p_token: prop_('SIGMA_TOKEN'), p_hasil: [], p_galat: String(err.message || err) }); } catch (e) { /* abaikan */ }
    throw err;
  } finally {
    kunci.releaseLock();
  }
  return 'diproses: ' + total;
}

/** Web app: {aksi:"proses"} → bangunkan antrean. {aksi:"unggah", access_token, nama, mime, data} → simpan gambar. */
function doPost(e) {
  var keluar = function (o) { return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON); };
  try {
    var req = JSON.parse((e && e.postData && e.postData.contents) || '{}');
    if (req.aksi === 'proses') return keluar({ status: 'ok', hasil: prosesAntrean() });
    if (req.aksi === 'unggah') return keluar(unggah_(req));
    return keluar({ status: 'error', message: 'Aksi tidak dikenal.' });
  } catch (err) {
    return keluar({ status: 'error', message: String(err.message || err).slice(0, 300) });
  }
}
function doGet() {
  return ContentService.createTextOutput(JSON.stringify({ status: 'ok', layanan: 'SIGMA Pengirim', versi: VERSI }))
    .setMimeType(ContentService.MimeType.JSON);
}

function unggah_(req) {
  var folderId = prop_('FOLDER_GAMBAR_ID');
  if (!folderId) return { status: 'error', message: 'Folder gambar belum diatur (FOLDER_GAMBAR_ID).' };
  if (!req.access_token || String(req.access_token).length > 4000) return { status: 'error', message: 'Sesi tidak valid.' };
  var saya = rpc_('saya', {}, 'sigma', req.access_token);          // pemeriksaan hak di database dengan sesi pengguna
  if (!saya || !saya.level) return { status: 'error', message: 'Akun tidak memiliki akses SIGMA.' };
  if (!/^image\/(jpeg|png|webp|gif)$/.test(req.mime || '')) return { status: 'error', message: 'Format gambar tidak didukung.' };
  var bytes = Utilities.base64Decode(String(req.data || ''));
  if (!bytes.length || bytes.length > 5 * 1024 * 1024) return { status: 'error', message: 'Ukuran gambar 1 B – 5 MB.' };
  var nama = Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyyyMMdd_HHmmss') + '_' + String(req.nama || 'gambar').replace(/[^\w.\- ]+/g, '_').slice(0, 80);
  var file = DriveApp.getFolderById(folderId).createFile(Utilities.newBlob(bytes, req.mime, nama));
  file.setDescription('Diunggah lewat SIGMA oleh ' + saya.email);
  try { file.setSharing(DriveApp.Access.ANYONE_WITH_LINK, DriveApp.Permission.VIEW); }
  catch (e) { return { status: 'error', message: 'Gambar tersimpan tetapi tidak bisa dibagikan publik (kebijakan Drive UGM?): ' + e.message }; }
  return { status: 'ok', id: file.getId(), url: 'https://drive.google.com/thumbnail?id=' + file.getId() + '&sz=w1200' };
}

/** Uji koneksi + catat detak (sisa kuota) di SIGMA. */
function cekKoneksi() {
  var r = rpc_('sigma_lapor', { p_token: prop_('SIGMA_TOKEN', true), p_hasil: [], p_kuota: MailApp.getRemainingDailyQuota() });
  Logger.log('Koneksi OK. Sisa kuota email hari ini: ' + MailApp.getRemainingDailyQuota() + ' · ' + JSON.stringify(r));
}

/** Pemicu tiap 10 menit (hapus pemicu lama fungsi yang sama dulu). */
function pasangPemicu() {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'prosesAntrean') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('prosesAntrean').timeBased().everyMinutes(10).create();
  Logger.log('Pemicu prosesAntrean tiap 10 menit terpasang.');
}

/** SEKALI: impor file draf HTML lama (folder Broadcast) ke database SIGMA, termasuk data formulir (data-json) agar bisa diedit. */
function imporDrafLama() {
  var folder = DriveApp.getFolderById(prop_('FOLDER_DRAF_ID', true));
  var it = folder.getFiles(), daftar = [], total = { diimpor: 0, dilewati: 0 };
  var kirimBatch = function () {
    if (!daftar.length) return;
    var r = rpc_('sigma_impor_draf', { p_token: prop_('SIGMA_TOKEN', true), p_daftar: daftar });
    total.diimpor += r.diimpor; total.dilewati += r.dilewati; daftar = [];
  };
  while (it.hasNext()) {
    var f = it.next();
    if (!/\.html?$/i.test(f.getName())) continue;
    var html = f.getBlob().getDataAsString('UTF-8'), isian = null;
    var m = html.match(/data-json="([A-Za-z0-9+\/=]+)"/);
    if (m) { try { isian = JSON.parse(Utilities.newBlob(Utilities.base64Decode(m[1])).getDataAsString('UTF-8')); } catch (e) { isian = null; } }
    var t = html.match(/<title>([\s\S]*?)<\/title>/i);
    var judul = (isian && isian.judul) || (t && t[1].trim()) || f.getName().replace(/^Draft_|_\d{8}_\d{6}\.html?$/g, '').replace(/_/g, ' ');
    daftar.push({ drive_file_id: f.getId(), judul: judul, html: html, isian: isian, dibuat: f.getDateCreated().toISOString() });
    if (daftar.length >= 10) kirimBatch();
  }
  kirimBatch();
  Logger.log('Impor draf lama: ' + JSON.stringify(total));
}
