/**
 * SIPINTAS KP — Email terima kasih penilaian dosen pembimbing. GAS di akun OFFICIAL geodesi@ugm.ac.id (17 Des 2026)
 * ---------------------------------------------------------------------------------------------
 * Setelah dosen pembimbing mengirim & mengunci nilai KP di SIPINTAS, database (trigger) memasukkan email ke antrean
 * sipintas.kp_email_antrean — hanya bila admin KP menyalakannya (Admin KP → Email penilaian). GAS ini hanya:
 *   ambil antrean (gerbang.kp_email_ambil, bertoken) → susun email → MailApp (sesuai sisa kuota) → lapor hasil.
 * Isi email tidak pernah datang dari browser, dan GAS ini tidak perlu di-deploy sebagai web app.
 *
 * PASANG (sekali, login sebagai geodesi@ugm.ac.id):
 *   a. script.google.com → New project "SIPINTAS KP Email Penilaian" → tempel file ini → simpan.
 *   b. Project Settings → Time zone: (GMT+07:00) Jakarta. Script Properties:
 *        SUPABASE_URL   https://gijdcrfrdhohenujudgc.supabase.co
 *        SUPABASE_KEY   sb_publishable_…   (publishable key — sama dengan js/mydtgd-auth.js)
 *        KP_EMAIL_TOKEN kpe_…              (SIPINTAS → Kerja Praktik → Admin → Email penilaian → Buat token GAS)
 *   c. Jalankan cekKoneksi() → izinkan akses (Gmail, layanan eksternal). Log: "Koneksi OK".
 *      Status "GAS terakhir menghubungi" di tab Email penilaian ikut diperbarui.
 *   d. Jalankan pasangPemicu() (tiap 5 menit).
 *   e. Nyalakan "Kirim email terima kasih" di tab Email penilaian.
 */
var VERSI = 'kp-email-gas-1.0';
var BATAS_DETIK = 240;
var NAMA_BULAN = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];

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

/** "2026-10-31" → "31 Oktober 2026" (tanpa zona waktu). */
function tgl_(iso) {
  if (!iso) return '-';
  var p = String(iso).slice(0, 10).split('-');
  if (p.length !== 3) return String(iso);
  return Number(p[2]) + ' ' + NAMA_BULAN[Number(p[1]) - 1] + ' ' + p[0];
}
function rentang_(a, b) {
  if (!a && !b) return '-';
  return tgl_(a) + ' – ' + tgl_(b);
}
function angka_(x) {
  if (x === null || x === undefined || x === '') return '-';
  return Number(x).toFixed(2).replace('.', ',');
}

function baris_(label, isi) {
  return '<tr><td style="padding:7px 12px 7px 0;color:#64748b;font-size:14px;vertical-align:top;white-space:nowrap">' + label +
         '</td><td style="padding:7px 0;font-size:14px;color:#0f172a;vertical-align:top">' + isi + '</td></tr>';
}

/** Susun subjek, HTML, dan teks polos untuk satu email antrean. */
function susun_(n) {
  var d = n.data || {}, dosen = (d.dosen && d.dosen.nama) || 'Bapak/Ibu Dosen';
  var mhs = d.mahasiswa || [];
  var judul = d.judul_realisasi || d.judul_usulan || '';
  var label = d.judul_realisasi ? 'Judul realisasi' : 'Judul (usulan)';
  var pembaruan = n.jenis === 'pembaruan';
  var lokasi = esc_(d.instansi || '-') + (d.alamat_instansi ? '<br><span style="color:#64748b">' + esc_(d.alamat_instansi) + '</span>' : '');
  var namaMhs = mhs.map(function (m) { return m.nama; });
  var subjek = (pembaruan ? '[Pembaruan] ' : '') + 'Terima kasih atas penilaian Kerja Praktik – Kelompok ' + d.kelompok_no +
               (d.instansi ? ' (' + String(d.instansi).slice(0, 80) + ')' : '');
  var tabelMhs =
    '<table style="width:100%;border-collapse:collapse;margin:8px 0 4px;font-size:14px">' +
      '<tr style="background:#f5f7fb">' +
        '<th style="text-align:left;padding:8px 10px;border-bottom:1px solid #e5e9f0;color:#475569;font-size:12px">No</th>' +
        '<th style="text-align:left;padding:8px 10px;border-bottom:1px solid #e5e9f0;color:#475569;font-size:12px">NIM</th>' +
        '<th style="text-align:left;padding:8px 10px;border-bottom:1px solid #e5e9f0;color:#475569;font-size:12px">Nama</th>' +
        '<th style="text-align:right;padding:8px 10px;border-bottom:1px solid #e5e9f0;color:#475569;font-size:12px">Nilai</th></tr>' +
      mhs.map(function (m, i) {
        return '<tr><td style="padding:8px 10px;border-bottom:1px solid #eef1f6">' + (i + 1) + '</td>' +
               '<td style="padding:8px 10px;border-bottom:1px solid #eef1f6;white-space:nowrap">' + esc_(m.nim || '-') + '</td>' +
               '<td style="padding:8px 10px;border-bottom:1px solid #eef1f6">' + esc_(m.nama) + '</td>' +
               '<td style="padding:8px 10px;border-bottom:1px solid #eef1f6;text-align:right;font-weight:700">' + angka_(m.nilai) + '</td></tr>';
      }).join('') +
    '</table>' +
    '<p style="margin:0 0 4px;font-size:12px;color:#94a3b8">Nilai = penilaian ' + esc_(d.komponen || 'Dosen Pembimbing') +
      (d.bobot ? ' (bobot ' + Number(d.bobot) + '% dari nilai akhir KP)' : '') + ', skala 0–100.</p>';
  var pembuka = pembaruan
    ? 'Penilaian Kerja Praktik berikut telah <strong>diperbarui</strong> di SIPINTAS. Terima kasih atas waktu dan perhatian Bapak/Ibu. Berikut rekap terbaru:'
    : 'Terima kasih telah melakukan penilaian Kerja Praktik sebagai <strong>dosen pembimbing</strong> melalui SIPINTAS. Berikut rekap penilaian yang telah Bapak/Ibu kirim:';
  var html =
    '<div style="font-family:\'Plus Jakarta Sans\',Arial,sans-serif;color:#0f172a;max-width:640px;border:1px solid #e5e9f0;border-radius:16px;overflow:hidden">' +
      '<div style="background:linear-gradient(90deg,#071629,#12305a);padding:22px;text-align:center">' +
        '<div style="color:#f2b705;font-size:12px;font-weight:800;letter-spacing:.12em;text-transform:uppercase">SIPINTAS · Kerja Praktik</div>' +
        '<h2 style="color:#fff;margin:6px 0 0;font-size:20px">' + (pembaruan ? 'Pembaruan Penilaian Kerja Praktik' : 'Terima Kasih atas Penilaian Kerja Praktik') + '</h2></div>' +
      '<div style="padding:26px 28px;line-height:1.6">' +
        '<p>Yth. <strong>' + esc_(dosen) + '</strong>,</p><p>' + pembuka + '</p>' +
        '<table style="width:100%;border-collapse:collapse;margin:14px 0 18px">' +
          baris_('Kelompok', 'Kelompok ' + esc_(d.kelompok_no) + (d.periode ? ' · KP ' + esc_(d.periode) : '')) +
          baris_('Mahasiswa', esc_(namaMhs.join(', ') || '-')) +
          baris_('Lokasi KP', lokasi) +
          baris_('Pelaksanaan', esc_(rentang_(d.tanggal_mulai, d.tanggal_selesai))) +
          baris_(label, esc_(judul || '-')) +
          baris_('Tanggal penilaian', '<strong>' + esc_(tgl_(d.tanggal_penilaian)) + '</strong>') +
        '</table>' +
        '<div style="font-weight:700;font-size:14px;margin-top:6px">Nilai per mahasiswa</div>' + tabelMhs +
        (d.url ? '<div style="text-align:center;margin:24px 0 8px"><a href="' + esc_(d.url) + '" target="_blank" style="background:#1b5fd1;color:#fff;padding:11px 22px;text-decoration:none;border-radius:999px;font-weight:700;display:inline-block">Buka SIPINTAS Kerja Praktik</a></div>' : '') +
        '<p style="font-size:14px;color:#64748b">Email ini sekaligus menjadi catatan bahwa penilaian telah dikirim. Bila ada data yang perlu dikoreksi, silakan membalas email ini atau menghubungi admin Kerja Praktik.</p>' +
        '<p style="font-size:12px;color:#94a3b8;margin-top:22px;border-top:1px dashed #e5e9f0;padding-top:12px;font-style:italic">' +
          '*Email dikirim otomatis oleh MyDTGD saat nilai dosen pembimbing dikirim dan dikunci di SIPINTAS.</p>' +
      '</div>' +
      '<div style="background:#f5f7fb;padding:14px;text-align:center;font-size:12px;color:#94a3b8;border-top:1px solid #e5e9f0">Departemen Teknik Geodesi FT UGM · MyDTGD</div>' +
    '</div>';
  var teks = (pembaruan ? 'Pembaruan Penilaian Kerja Praktik' : 'Terima kasih atas penilaian Kerja Praktik') + '\n\n' +
             'Yth. ' + dosen + ',\n\n' +
             'Kelompok ' + d.kelompok_no + (d.periode ? ' (KP ' + d.periode + ')' : '') + '\n' +
             'Lokasi KP: ' + (d.instansi || '-') + (d.alamat_instansi ? ', ' + d.alamat_instansi : '') + '\n' +
             'Pelaksanaan: ' + rentang_(d.tanggal_mulai, d.tanggal_selesai) + '\n' +
             label + ': ' + (judul || '-') + '\n' +
             'Tanggal penilaian: ' + tgl_(d.tanggal_penilaian) + '\n\n' +
             'Nilai per mahasiswa:\n' + mhs.map(function (m, i) { return (i + 1) + '. ' + (m.nim || '-') + ' ' + m.nama + ': ' + angka_(m.nilai); }).join('\n') +
             '\n\n' + (d.url || '');
  return { subjek: subjek, html: html, teks: teks };
}

/** Satu putaran: ambil → kirim → lapor, diulang sampai antrean kosong, kuota habis, atau waktu hampir habis. */
function prosesAntrean() {
  var kunci = LockService.getScriptLock();
  if (!kunci.tryLock(5000)) return 'sedang berjalan';
  var mulai = Date.now(), total = 0;
  try {
    var token = prop_('KP_EMAIL_TOKEN', true);
    while ((Date.now() - mulai) / 1000 < BATAS_DETIK) {
      var data = rpc_('kp_email_ambil', { p_token: token, p_kuota: MailApp.getRemainingDailyQuota(), p_maks: 20, p_versi: VERSI });
      if (!data || !data.ada) break;
      var cfg = data.pengaturan || {}, hasil = [];
      (data.email || []).forEach(function (n) {
        try {
          var e = susun_(n);
          var o = { to: n.kepada, subject: e.subjek, htmlBody: e.html, body: e.teks, name: cfg.nama_pengirim || 'Departemen Teknik Geodesi UGM' };
          if (n.cc && n.cc.length) o.cc = n.cc.join(',');
          if (n.balas_ke) o.replyTo = n.balas_ke;
          MailApp.sendEmail(o);
          hasil.push({ id: n.id, ok: true });
        } catch (err) {
          hasil.push({ id: n.id, ok: false, galat: String(err.message || err).slice(0, 300) });
        }
      });
      rpc_('kp_email_lapor', { p_token: token, p_hasil: hasil, p_kuota: MailApp.getRemainingDailyQuota() });
      total += hasil.length;
      if (!hasil.length) break;
    }
  } catch (err) {
    try { rpc_('kp_email_lapor', { p_token: prop_('KP_EMAIL_TOKEN'), p_hasil: [], p_galat: String(err.message || err) }); } catch (e) { /* abaikan */ }
    throw err;
  } finally {
    kunci.releaseLock();
  }
  return 'diproses: ' + total;
}

/** Uji koneksi + catat detak (sisa kuota) di tab Email penilaian. */
function cekKoneksi() {
  var r = rpc_('kp_email_lapor', { p_token: prop_('KP_EMAIL_TOKEN', true), p_hasil: [], p_kuota: MailApp.getRemainingDailyQuota() });
  Logger.log('Koneksi OK. Sisa kuota email hari ini: ' + MailApp.getRemainingDailyQuota() + ' · ' + JSON.stringify(r));
}

/** Pemicu tiap 5 menit (hapus pemicu lama fungsi yang sama dulu). */
function pasangPemicu() {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === 'prosesAntrean') ScriptApp.deleteTrigger(t); });
  ScriptApp.newTrigger('prosesAntrean').timeBased().everyMinutes(5).create();
  Logger.log('Pemicu prosesAntrean tiap 5 menit terpasang.');
}
