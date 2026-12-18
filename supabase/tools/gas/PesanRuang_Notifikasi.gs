/**
 * Pesan Ruang — Notifikasi email. GAS di akun OFFICIAL geodesi@ugm.ac.id (MyDTGD v2.0, 23 Nov 2026)
 * ---------------------------------------------------------------------------------------------
 * Menggantikan "GAS CC Email" dan "Pesan Ruang" (Drive folder Pesan Ruang) — keduanya web app ANYONE_ANONYMOUS tanpa token:
 * siapa pun yang tahu URL "GAS CC Email" bisa menyuruh akun official mengirim email HTML ke alamat mana pun.
 * Sekarang isi email TIDAK lagi datang dari browser. Antrean dibuat di database (pesanruang.notifikasi) oleh RPC
 * pesan/ubah/hapus yang sudah memeriksa hak pengguna; GAS ini hanya:
 *   ambil antrean (gerbang.pesanruang_ambil, bertoken) → susun email → MailApp (sesuai sisa kuota) → lapor hasil.
 * Pemicu tiap 5 menit + "dorongan" dari halaman Pesan Ruang setelah memesan (doPost {aksi:"proses"}; tanpa data).
 *
 * PASANG (sekali, login sebagai geodesi@ugm.ac.id):
 *   a. script.google.com → New project "Pesan Ruang Notifikasi" → tempel file ini (boleh juga mengganti isi project
 *      "GAS CC Email" lama, lalu buat deployment BARU).
 *   b. Project Settings → Time zone: (GMT+07:00) Jakarta. Script Properties:
 *        SUPABASE_URL   https://gijdcrfrdhohenujudgc.supabase.co
 *        SUPABASE_KEY   sb_publishable_…   (publishable key — sama dengan js/mydtgd-auth.js)
 *        PR_TOKEN       prg_…              (Pesan Ruang → Kelola → Notifikasi → Buat token GAS; superadmin)
 *   c. Jalankan cekKoneksi() → izinkan akses (Gmail, layanan eksternal). Hasil di log: "Koneksi OK".
 *   d. Jalankan pasangPemicu() (tiap 5 menit).
 *   e. Deploy → New deployment → Web app: Execute as "Me (geodesi@ugm.ac.id)", Who has access "Anyone".
 *      Salin URL …/exec ke Pesan Ruang → Kelola → Pengaturan → URL web app GAS.
 *   f. Setelah berjalan: Manage deployments di project lama "GAS CC Email" & "Pesan Ruang" → Archive.
 */
var VERSI = 'pesanruang-gas-1.2'; // 1.2 (6 Des 2026): banyak ruang sekaligus, periodik hari kerja, tanggal libur dilewati
                                  // 1.1 (26 Nov 2026): email undangan peserta (opsional)
var BATAS_DETIK = 240;
var NAMA_HARI = ['Minggu', 'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];
var NAMA_BULAN = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
var KODE_HARI = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA'];

function prop_(k, wajib) {
  var v = PropertiesService.getScriptProperties().getProperty(k);
  if (wajib && !v) throw new Error('Script Property ' + k + ' belum diisi.');
  return v;
}

function rpc_(nama, body) {
  var url = prop_('SUPABASE_URL', true).replace(/\/$/, '') + '/rest/v1/rpc/' + nama;
  var res = UrlFetchApp.fetch(url, {
    method: 'post', contentType: 'application/json', muteHttpExceptions: true,
    headers: { apikey: prop_('SUPABASE_KEY', true), 'Content-Profile': 'gerbang', 'Accept-Profile': 'gerbang' },
    payload: JSON.stringify(body || {})
  });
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

function tgl_(iso) {                       // "2026-11-24" → Date (tengah hari, aman zona waktu)
  var p = String(iso).split('-');
  return new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]), 12);
}
function tglPanjang_(iso) {
  var d = tgl_(iso);
  return NAMA_HARI[d.getDay()] + ', ' + d.getDate() + ' ' + NAMA_BULAN[d.getMonth()] + ' ' + d.getFullYear();
}
function tglPendek_(iso) {
  var d = tgl_(iso);
  return d.getDate() + ' ' + NAMA_BULAN[d.getMonth()].slice(0, 3) + ' ' + d.getFullYear();
}

/** Teks jadwal + tautan Google Calendar (dengan aturan perulangan untuk seri). */
function jadwal_(d) {
  var hari = d.hari_ulang || [];
  var hariSeri = hari.map(function (h) { return NAMA_HARI[h]; });
  var hariKerja = hari.length === 5 && [1, 2, 3, 4, 5].every(function (h) { return hari.indexOf(h) >= 0; });
  var teks, rrule = '';
  if (hari.length && d.jumlah > 1) {
    // berulang mingguan, atau periodik hari kerja (Senin–Jumat)
    teks = (hariKerja ? 'Setiap hari kerja (Senin–Jumat)' : 'Setiap ' + hariSeri.join(', ')) + ' · ' + tglPendek_(d.tanggal_awal) + ' – ' +
           tglPendek_(d.tanggal_akhir) + ' (' + d.jumlah + (d.tipe === 'berulang' ? ' pertemuan)' : ' hari)');
    rrule = 'RRULE:FREQ=WEEKLY;BYDAY=' + hari.map(function (h) { return KODE_HARI[h]; }).join(',') +
            ';UNTIL=' + String(d.tanggal_akhir).replace(/-/g, '') + 'T235959Z';
  } else if (d.jumlah > 1) {
    teks = 'Setiap hari · ' + tglPendek_(d.tanggal_awal) + ' – ' + tglPendek_(d.tanggal_akhir) + ' (' + d.jumlah + ' hari)';
    rrule = 'RRULE:FREQ=DAILY;UNTIL=' + String(d.tanggal_akhir).replace(/-/g, '') + 'T235959Z';
  } else {
    teks = tglPanjang_(d.tanggal_awal);
  }
  var lewati = (d.dilewati || []).filter(function (t) { return t >= d.tanggal_awal && t <= d.tanggal_akhir; });
  if (lewati.length && rrule) {
    // tanggal libur yang dilewati (akhir pekan sudah tidak termasuk BYDAY)
    var ex = lewati.filter(function (t) { var g = tgl_(t).getDay(); return !hari.length || hari.indexOf(g) >= 0; });
    if (ex.length) teks += ' · tidak termasuk ' + ex.map(tglPendek_).join(', ');
    if (ex.length) rrule += '\nEXDATE;TZID=Asia/Jakarta:' + ex.map(function (t) { return String(t).replace(/-/g, '') + 'T' + d.mulai.replace(':', '') + '00'; }).join(',');
  }
  var t = String(d.tanggal_awal).replace(/-/g, '');
  var dates = t + 'T' + d.mulai.replace(':', '') + '00/' + t + 'T' + d.selesai.replace(':', '') + '00';
  var cal = 'https://calendar.google.com/calendar/render?action=TEMPLATE' +
    '&text=' + encodeURIComponent(d.acara) + '&dates=' + dates + '&ctz=Asia%2FJakarta' +
    '&details=' + encodeURIComponent('Pemesanan ruang via MyDTGD · Pesan Ruang') +
    '&location=' + encodeURIComponent('Departemen Teknik Geodesi UGM — ' + ruangTeks_(d)) +
    (rrule ? '&recur=' + encodeURIComponent(rrule) : '');
  return { teks: teks, cal: cal };
}

/** Nama ruang; untuk pesanan banyak ruang: "III.1–III.7 (7 ruang)". */
function ruangTeks_(d) {
  if (d.jumlah_ruang > 1) return (d.ruang_teks || (d.ruang_daftar || []).join(', ')) + ' (' + d.jumlah_ruang + ' ruang)';
  return d.ruang_nama || d.ruang;
}

function baris_(label, isi) {
  return '<tr><td style="padding:10px;border-bottom:1px solid #e5e9f0;font-weight:700;width:34%;color:#0b1f3a;vertical-align:top">' + label +
         '</td><td style="padding:10px;border-bottom:1px solid #e5e9f0;color:#334155">' + isi + '</td></tr>';
}

function susun_(n, cfg) {
  var d = n.data || {}, j = jadwal_(d);
  var judul = { baru: 'Konfirmasi Pemesanan Ruang', ubah: 'Perubahan Agenda Ruang', batal: 'Pembatalan Agenda Ruang', undangan: 'Undangan Kegiatan' }[n.jenis] || 'Pesan Ruang';
  var awalan = { baru: '[KONFIRMASI]', ubah: '[PERUBAHAN]', batal: '[PEMBATALAN]', undangan: '[UNDANGAN]' }[n.jenis] || '[PESAN RUANG]';
  var subjek = awalan + (n.jenis === 'undangan' ? ' Kegiatan DTGD: ' : ' Pemesanan Ruang DTGD: ') + String(d.acara || '').slice(0, 120);
  var pembuka = {
    baru: 'Terima kasih telah melakukan pemesanan ruang melalui <strong>MyDTGD · Pesan Ruang</strong>. Pesanan Anda telah tercatat. Anda dapat menyimpan jadwal ini ke kalender pribadi melalui tombol di bawah:',
    ubah: 'Agenda berikut telah <strong>diubah</strong>' + (d.oleh ? ' oleh ' + esc_(d.oleh) : '') + '. Berikut jadwal terbaru:',
    undangan: 'Anda tercatat sebagai <strong>peserta</strong> kegiatan berikut' + (d.oleh ? ' (diatur oleh ' + esc_(d.oleh) + ')' : '') + '. Agenda ini juga tampil di Pengingat portal MyDTGD Anda. Simpan ke kalender pribadi melalui tombol di bawah:',
    batal: 'Agenda berikut telah <strong>dibatalkan</strong>' + (d.oleh ? ' oleh ' + esc_(d.oleh) : '') + ' sehingga ruangan kembali tersedia.'
  }[n.jenis];
  var tabel = baris_('Agenda', esc_(d.acara)) +
              baris_('Ruangan', '<span style="color:#1b5fd1;font-weight:700">' + esc_(ruangTeks_(d)) + '</span>') +
              baris_('Waktu', esc_(j.teks) + '<br>' + esc_(d.mulai) + ' – ' + esc_(d.selesai) + ' WIB') +
              baris_('PIC', esc_(d.pic)) +
              baris_('Partisipan', d.peserta != null ? esc_(d.peserta) + ' orang' : '-') +
              (d.undangan_peserta && d.undangan_peserta.length ? baris_('Peserta', d.undangan_peserta.map(esc_).join(', ')) : '');
  if (n.jenis === 'ubah' && d.sebelum) {
    var s = d.sebelum;
    tabel += baris_('Sebelumnya', '<span style="color:#64748b">' + esc_(tglPanjang_(s.tanggal)) + ', ' + esc_(s.mulai) + ' – ' + esc_(s.selesai) +
                    ' · ' + esc_(s.ruang) + (s.acara !== d.acara ? '<br>' + esc_(s.acara) : '') + '</span>');
  }
  var tombol = n.jenis === 'batal' ? '' :
    '<div style="text-align:center;margin:26px 0"><a href="' + esc_(j.cal) + '" target="_blank" style="background:#1b5fd1;color:#fff;padding:12px 24px;text-decoration:none;border-radius:999px;font-weight:700;display:inline-block">+ Tambahkan ke Google Calendar</a></div>';
  var html =
    '<div style="font-family:\'Plus Jakarta Sans\',Arial,sans-serif;color:#0f172a;max-width:600px;border:1px solid #e5e9f0;border-radius:16px;overflow:hidden">' +
      '<div style="background:linear-gradient(90deg,#071629,#12305a);padding:22px;text-align:center">' +
        '<div style="color:#f2b705;font-size:12px;font-weight:800;letter-spacing:.12em;text-transform:uppercase">Agenda Kegiatan Kantor DTGD</div>' +
        '<h2 style="color:#fff;margin:6px 0 0;font-size:20px">' + judul + '</h2></div>' +
      '<div style="padding:26px 28px;line-height:1.6">' +
        '<p>Yth. <strong>' + (n.jenis === 'undangan' ? 'Bapak/Ibu' : esc_(d.pic)) + '</strong>,</p><p>' + pembuka + '</p>' + tombol +
        '<table style="width:100%;border-collapse:collapse;margin:18px 0">' + tabel + '</table>' +
        (n.jenis === 'batal' ? '' : '<p style="font-size:14px;color:#64748b">Harap datang tepat waktu dan menjaga kebersihan ruangan setelah digunakan.</p>') +
        '<p style="font-size:14px;color:#64748b">Lihat agenda: <a href="' + esc_(cfg.url_publik) + '" style="color:#1b5fd1">' + esc_(cfg.url_publik) + '</a>' +
        (cfg.kontak_admin ? '<br>Pertanyaan & konfirmasi: ' + esc_(cfg.kontak_admin) : '') + '</p>' +
        '<p style="font-size:12px;color:#94a3b8;margin-top:22px;border-top:1px dashed #e5e9f0;padding-top:12px;font-style:italic">' +
          '*Anda menerima email ini karena merupakan pemesan, peserta, atau undangan kegiatan. Email dikirim otomatis — mohon tidak membalas.</p>' +
      '</div>' +
      '<div style="background:#f5f7fb;padding:14px;text-align:center;font-size:12px;color:#94a3b8;border-top:1px solid #e5e9f0">Departemen Teknik Geodesi FT UGM · MyDTGD</div>' +
    '</div>';
  var teks = judul + '\n\n' + d.acara + '\nRuangan: ' + ruangTeks_(d) + '\nWaktu: ' + j.teks + ', ' + d.mulai + '–' + d.selesai +
             ' WIB\nPIC: ' + d.pic + '\n\n' + cfg.url_publik;
  return { subjek: subjek, html: html, teks: teks };
}

/** Satu putaran: ambil → kirim → lapor, diulang sampai antrean kosong, kuota habis, atau waktu hampir habis. */
function prosesAntrean() {
  var kunci = LockService.getScriptLock();
  if (!kunci.tryLock(5000)) return 'sedang berjalan';
  var mulai = Date.now(), total = 0;
  try {
    var token = prop_('PR_TOKEN', true);
    while ((Date.now() - mulai) / 1000 < BATAS_DETIK) {
      var data = rpc_('pesanruang_ambil', { p_token: token, p_kuota: MailApp.getRemainingDailyQuota(), p_maks: 30, p_versi: VERSI });
      if (!data || !data.ada) break;
      var cfg = data.pengaturan, hasil = [];
      (data.notifikasi || []).forEach(function (n) {
        try {
          var e = susun_(n, cfg);
          var o = { to: n.kepada, subject: e.subjek, htmlBody: e.html, body: e.teks, name: cfg.nama_pengirim };
          if (n.cc && n.cc.length) o.cc = n.cc.join(',');
          if (cfg.balas_ke) o.replyTo = cfg.balas_ke;
          MailApp.sendEmail(o);
          hasil.push({ id: n.id, ok: true });
        } catch (err) {
          hasil.push({ id: n.id, ok: false, galat: String(err.message || err).slice(0, 300) });
        }
      });
      rpc_('pesanruang_lapor', { p_token: token, p_hasil: hasil, p_kuota: MailApp.getRemainingDailyQuota() });
      total += hasil.length;
      if (!hasil.length) break;
    }
  } catch (err) {
    try { rpc_('pesanruang_lapor', { p_token: prop_('PR_TOKEN'), p_hasil: [], p_galat: String(err.message || err) }); } catch (e) { /* abaikan */ }
    throw err;
  } finally {
    kunci.releaseLock();
  }
  return 'diproses: ' + total;
}

/** Web app: {aksi:"proses"} → bangunkan antrean (tidak menerima isi email dari luar). */
function doPost(e) {
  var keluar = function (o) { return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON); };
  try {
    var req = JSON.parse((e && e.postData && e.postData.contents) || '{}');
    if (req.aksi === 'proses') return keluar({ status: 'ok', hasil: prosesAntrean() });
    return keluar({ status: 'error', message: 'Aksi tidak dikenal.' });
  } catch (err) {
    return keluar({ status: 'error', message: String(err.message || err).slice(0, 300) });
  }
}
function doGet() {
  return ContentService.createTextOutput(JSON.stringify({ status: 'ok', layanan: 'Pesan Ruang Notifikasi', versi: VERSI }))
    .setMimeType(ContentService.MimeType.JSON);
}

/** Uji koneksi + catat detak (sisa kuota) di Pesan Ruang → Kelola. */
function cekKoneksi() {
  var r = rpc_('pesanruang_lapor', { p_token: prop_('PR_TOKEN', true), p_hasil: [], p_kuota: MailApp.getRemainingDailyQuota() });
  Logger.log('Koneksi OK. Sisa kuota email hari ini: ' + MailApp.getRemainingDailyQuota() + ' · ' + JSON.stringify(r));
}

/** Pemicu tiap 5 menit (hapus pemicu lama fungsi yang sama dulu). */
function pasangPemicu() {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'prosesAntrean') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('prosesAntrean').timeBased().everyMinutes(5).create();
  Logger.log('Pemicu prosesAntrean tiap 5 menit terpasang.');
}
