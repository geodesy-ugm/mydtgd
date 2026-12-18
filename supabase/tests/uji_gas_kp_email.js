// Uji GAS email penilaian KP di Node (MailApp/UrlFetchApp/Lock tiruan). Jalankan: node supabase/tests/uji_gas_kp_email.js [keluaran.html]
const fs = require('fs'), vm = require('vm'), assert = require('assert');
const kode = fs.readFileSync(__dirname + '/../tools/gas/KP_Email_Penilaian.gs', 'utf8');
const terkirim = [], laporan = [];
let lulus = 0; const ok = (b, m) => { assert.ok(b, m); lulus++; console.log('OK  ' + m); };
const dataKel = {
  periode: '2026/2027', kelompok_no: 18, instansi: 'Balai Penyelidikan dan Pengembangan Teknologi Kebencanaan Geologi Yogyakarta',
  alamat_instansi: 'Jl. Cendana No. 15, Yogyakarta', tanggal_mulai: '2026-10-01', tanggal_selesai: '2026-10-31',
  judul_realisasi: 'Pemantauan Sesar Opak', judul_usulan: 'Usulan', tanggal_penilaian: '2026-11-20', komponen: 'Dosen Pembimbing', bobot: 60.000,
  dosen: { nama: 'Cecep Pratama, S.Si., M.Si., D.Sc.', kode: 'CPR' }, url: 'https://sms.ft.ugm.ac.id/dtgd/sipintas/index.html#/kp',
  mahasiswa: [{ nim: '23/522347/TK/57xxx', nama: 'Mahasiswa <b>Satu</b>', nilai: 80 }, { nim: '23/521212/TK/57490', nama: 'Arya Putra Setianto', nilai: 80.5 }],
};
let antrean = [
  { id: 11, jenis: 'baru', kepada: 'dosen@ugm.ac.id', cc: ['sigitm@ugm.ac.id'], balas_ke: 'sigitm@ugm.ac.id', data: dataKel },
  { id: 12, jenis: 'pembaruan', kepada: 'gagal@ugm.ac.id', cc: [], balas_ke: null, data: Object.assign({}, dataKel, { judul_realisasi: null, alamat_instansi: null }) },
  { id: 13, jenis: 'baru', kepada: 'dosen2@ugm.ac.id', cc: [], balas_ke: null, data: Object.assign({}, dataKel, { judul_realisasi: null, alamat_instansi: null, tanggal_mulai: null, tanggal_selesai: null }) },
];
const ctx = {
  PropertiesService: { getScriptProperties: () => ({ getProperty: k => ({ SUPABASE_URL: 'https://x.supabase.co/', SUPABASE_KEY: 'k', KP_EMAIL_TOKEN: 'kpe_t' })[k] }) },
  LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock: () => {} }) },
  MailApp: { getRemainingDailyQuota: () => 100, sendEmail: o => { if (o.to.startsWith('gagal')) throw new Error('Invalid email: gagal@'); terkirim.push(o); } },
  UrlFetchApp: { fetch: (url, opt) => {
    const b = JSON.parse(opt.payload);
    assert.equal(b.p_token, 'kpe_t'); assert.equal(opt.headers['Content-Profile'], 'gerbang'); assert.ok(url.startsWith('https://x.supabase.co/rest/v1/rpc/'));
    let out;
    if (url.endsWith('kp_email_ambil')) { assert.equal(b.p_kuota, 100); out = { ada: antrean.length > 0, email: antrean, pengaturan: { nama_pengirim: 'Departemen Teknik Geodesi UGM' } }; antrean = []; }
    else { laporan.push(b); out = { terkirim: 0, gagal: 0 }; }
    return { getResponseCode: () => 200, getContentText: () => JSON.stringify(out) };
  } },
  ScriptApp: {}, Logger: { log: () => {} }, JSON, String, Date, Number, Error, Object,
};
vm.createContext(ctx); vm.runInContext(kode, ctx);
ok(ctx.prosesAntrean() === 'diproses: 3', 'satu putaran memproses 3 email');
ok(terkirim.length === 2, '2 terkirim, 1 gagal (alamat salah) tidak menghentikan yang lain');
const e = terkirim[0];
ok(e.to === 'dosen@ugm.ac.id' && e.cc === 'sigitm@ugm.ac.id' && e.replyTo === 'sigitm@ugm.ac.id' && e.name === 'Departemen Teknik Geodesi UGM',
   'To dosen, CC & balas-ke admin KP, nama pengirim departemen');
ok(e.subject === 'Terima kasih atas penilaian Kerja Praktik – Kelompok 18 (Balai Penyelidikan dan Pengembangan Teknologi Kebencanaan Geologi Yogyakarta)', 'subjek menyebut kelompok & instansi');
const h = e.htmlBody;
ok(h.includes('Yth. <strong>Cecep Pratama, S.Si., M.Si., D.Sc.</strong>'), 'sapaan nama dosen bergelar');
ok(h.includes('Mahasiswa &lt;b&gt;Satu&lt;/b&gt;') && !h.includes('<b>Satu</b>'), 'nama mahasiswa di-escape');
ok(h.includes('Jl. Cendana No. 15, Yogyakarta') && h.includes('1 Oktober 2026 – 31 Oktober 2026'), 'lokasi + alamat, pelaksanaan');
ok(h.includes('Judul realisasi') && h.includes('Pemantauan Sesar Opak'), 'judul realisasi');
ok(h.includes('<strong>20 November 2026</strong>'), 'tanggal penilaian (format Indonesia)');
ok(h.includes('>80,00<') && h.includes('>80,50<') && h.includes('bobot 60%'), 'nilai per mahasiswa (2 desimal, koma) + keterangan bobot');
ok(h.includes('href="https://sms.ft.ugm.ac.id/dtgd/sipintas/index.html#/kp"'), 'tombol ke SIPINTAS');
ok(e.body.includes('2. 23/521212/TK/57490 Arya Putra Setianto: 80,50') && e.body.includes('Tanggal penilaian: 20 November 2026'), 'versi teks polos lengkap');
const e3 = terkirim[1];
ok(e3.subject.startsWith('Terima kasih') && e3.htmlBody.includes('Judul (usulan)') && e3.htmlBody.includes('>Pelaksanaan</td><td style="padding:7px 0;font-size:14px;color:#0f172a;vertical-align:top">-<'),
   'tanpa judul realisasi → judul usulan diberi label; tanpa tanggal → "-"');
ok(!('cc' in e3) && !('replyTo' in e3), 'tanpa CC/balas-ke bila kosong');
const lap = laporan[0].p_hasil;
ok(lap.length === 3 && lap[0].ok && !lap[1].ok && /Invalid email/.test(lap[1].galat) && lap[2].ok, 'laporan ke database: 2 ok, 1 gagal dengan pesan');
// subjek pembaruan
const s2 = ctx.susun_({ jenis: 'pembaruan', data: dataKel });
ok(s2.subjek.startsWith('[Pembaruan] ') && s2.html.includes('diperbarui'), 'email pembaruan diberi tanda [Pembaruan]');
if (process.argv[2]) fs.writeFileSync(process.argv[2], '<!doctype html><meta charset="utf-8"><body style="background:#eef1f6;padding:24px">' + h + '</body>');
console.log(`\n${lulus} pemeriksaan lulus`);
