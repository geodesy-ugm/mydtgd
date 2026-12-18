// Uji GAS Pesan Ruang Notifikasi di Node (MailApp/UrlFetchApp/Lock tiruan). Jalankan: node supabase/tests/uji_gas_pesanruang.js
const fs = require('fs'), vm = require('vm'), assert = require('assert');
const kode = fs.readFileSync(__dirname + '/../tools/gas/PesanRuang_Notifikasi.gs', 'utf8');
const terkirim = [], laporan = [];
let antrean = [
  { id: 1, jenis: 'baru', kepada: 'a@ugm.ac.id', cc: ['b@ugm.ac.id', 'c@x.id'], data: { acara: 'Rapat <b>X</b>', ruang: 'RS.1', ruang_nama: 'RS.1', pic: 'Abdul "A"', peserta: 5,
    mulai: '09:00', selesai: '10:30', tipe: 'harian', tanggal_awal: '2026-11-24', tanggal_akhir: '2026-11-24', jumlah: 1 } },
  { id: 2, jenis: 'baru', kepada: 'gagal@ugm.ac.id', cc: [], data: { acara: 'Kuliah', ruang: 'III.4', pic: 'B', peserta: null, mulai: '07:00', selesai: '09:30',
    tipe: 'berulang', tanggal_awal: '2026-11-30', tanggal_akhir: '2026-12-16', jumlah: 6, hari_ulang: [1, 3] } },
  { id: 3, jenis: 'ubah', kepada: 'a@ugm.ac.id', cc: [], data: { acara: 'Rapat', ruang: 'RS.2', pic: 'A', mulai: '08:00', selesai: '09:00', tipe: 'harian',
    tanggal_awal: '2026-11-24', tanggal_akhir: '2026-11-24', jumlah: 1, oleh: 'Dwi', sebelum: { tanggal: '2026-11-24', ruang: 'RS.1', mulai: '09:00', selesai: '10:00', acara: 'Rapat' } } },
  { id: 4, jenis: 'batal', kepada: 'a@ugm.ac.id', cc: ['b@ugm.ac.id'], data: { acara: 'Rapat', ruang: 'RS.2', pic: 'A', mulai: '08:00', selesai: '09:00', tipe: 'periodik',
    tanggal_awal: '2026-11-24', tanggal_akhir: '2026-11-26', jumlah: 3 } },
];
const ctx = {
  PropertiesService: { getScriptProperties: () => ({ getProperty: k => ({ SUPABASE_URL: 'https://x.supabase.co', SUPABASE_KEY: 'k', PR_TOKEN: 'prg_t' })[k] }) },
  LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock: () => {} }) },
  MailApp: { getRemainingDailyQuota: () => 100, sendEmail: o => { if (o.to.startsWith('gagal')) throw new Error('Invalid email'); terkirim.push(o); } },
  UrlFetchApp: { fetch: (url, opt) => {
    const b = JSON.parse(opt.payload); assert.equal(b.p_token, 'prg_t'); assert.equal(opt.headers['Content-Profile'], 'gerbang');
    let out;
    if (url.endsWith('pesanruang_ambil')) { out = { ada: antrean.length > 0, notifikasi: antrean, pengaturan: { nama_pengirim: 'Pesan Ruang DTGD', url_publik: 'https://sms.ft.ugm.ac.id/dtgd/pesanruang/', kontak_admin: 'Pak Dwi' } }; antrean = []; }
    else { laporan.push(b); out = { terkirim: 0, gagal: 0 }; }
    return { getResponseCode: () => 200, getContentText: () => JSON.stringify(out) };
  } },
  ContentService: { createTextOutput: t => ({ setMimeType: () => t }), MimeType: { JSON: 'json' } },
  ScriptApp: {}, Logger: { log: () => {} }, encodeURIComponent, JSON, String, Date, Number, Error,
};
vm.createContext(ctx); vm.runInContext(kode, ctx);
const hasil = ctx.prosesAntrean();
assert.equal(hasil, 'diproses: 4');
assert.equal(terkirim.length, 3);
const e1 = terkirim[0];
assert.ok(e1.subject.startsWith('[KONFIRMASI]'));
assert.equal(e1.cc, 'b@ugm.ac.id,c@x.id');
assert.ok(e1.htmlBody.includes('Rapat &lt;b&gt;X&lt;/b&gt;') && !e1.htmlBody.includes('<b>X</b>'), 'acara di-escape');
assert.ok(e1.htmlBody.includes('Abdul &quot;A&quot;'), 'PIC di-escape');
assert.ok(e1.htmlBody.includes('dates=20261124T090000/20261124T103000'), 'tautan kalender');
assert.ok(e1.htmlBody.includes('Selasa, 24 November 2026'), 'tanggal Indonesia');
assert.ok(terkirim[1].subject.startsWith('[PERUBAHAN]') && terkirim[1].htmlBody.includes('Sebelumnya'), 'email perubahan');
assert.ok(terkirim[2].subject.startsWith('[PEMBATALAN]') && !terkirim[2].htmlBody.includes('Google Calendar'), 'email pembatalan tanpa tombol kalender');
assert.ok(terkirim[2].htmlBody.includes('Setiap hari'), 'periodik');
const lap = laporan[0].p_hasil;
assert.deepEqual(lap.map(x => x.ok), [true, false, true, true]);
assert.equal(lap[1].galat, 'Invalid email');
// email berulang (gagal kirim, tapi susun_ diuji langsung)
const e2 = ctx.susun_({ jenis: 'baru', data: { acara: 'Kuliah', ruang: 'III.4', pic: 'B', mulai: '07:00', selesai: '09:30', tipe: 'berulang', tanggal_awal: '2026-11-30', tanggal_akhir: '2026-12-16', jumlah: 6, hari_ulang: [1, 3] } }, { url_publik: 'u' });
assert.ok(e2.html.includes('Setiap Senin, Rabu') && e2.html.includes(encodeURIComponent('RRULE:FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20261216T235959Z')), 'RRULE mingguan');
assert.equal(ctx.doPost({ postData: { contents: '{"aksi":"kirim","to":"x"}' } }), JSON.stringify({ status: 'error', message: 'Aksi tidak dikenal.' }));
const e3 = ctx.susun_({ jenis: 'undangan', data: { acara: 'Rapat Departemen', ruang: 'RS.1', pic: 'Kadep', peserta: 30, mulai: '13:00', selesai: '15:00', tipe: 'harian',
  tanggal_awal: '2026-11-27', tanggal_akhir: '2026-11-27', jumlah: 1, oleh: 'Dwi', undangan_peserta: ['Seluruh Dosen', 'Bu <X>'] } }, { url_publik: 'u' });
assert.ok(e3.subjek.startsWith('[UNDANGAN] Kegiatan DTGD: Rapat Departemen'), 'subjek undangan');
assert.ok(e3.html.includes('Yth. <strong>Bapak/Ibu</strong>') && e3.html.includes('peserta</strong> kegiatan') && e3.html.includes('Seluruh Dosen, Bu &lt;X&gt;'), 'isi undangan');
assert.ok(e3.html.includes('Google Calendar'), 'undangan dengan tombol kalender');
// 1.2: banyak ruang + periodik hari kerja + libur dilewati
const e4 = ctx.susun_({ jenis: 'baru', data: { acara: 'Ujian Akhir Semester (UAS)', ruang: 'III.1', ruang_nama: 'III.1', jumlah_ruang: 7, ruang_teks: 'III.1–III.7',
  ruang_daftar: ['III.1', 'III.2', 'III.3', 'III.4', 'III.5', 'III.6', 'III.7'], pic: 'Akademik', mulai: '07:30', selesai: '09:30', tipe: 'periodik',
  tanggal_awal: '2026-12-07', tanggal_akhir: '2026-12-11', jumlah: 4, hari_ulang: [1, 2, 3, 4, 5], dilewati: ['2026-12-09'] } }, { url_publik: 'u' });
assert.ok(e4.html.includes('III.1–III.7 (7 ruang)') && e4.teks.includes('Ruangan: III.1–III.7 (7 ruang)'), 'email menyebut semua ruang');
assert.ok(e4.html.includes('Setiap hari kerja (Senin–Jumat)') && e4.html.includes('(4 hari)'), 'periodik hari kerja');
assert.ok(e4.html.includes('tidak termasuk 9 Des 2026'), 'tanggal libur disebut');
assert.ok(e4.html.includes(encodeURIComponent('RRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR;UNTIL=20261211T235959Z\nEXDATE;TZID=Asia/Jakarta:20261209T073000')), 'RRULE hari kerja + EXDATE');
console.log('SEMUA UJI GAS PESAN RUANG LULUS (21 pemeriksaan)');
