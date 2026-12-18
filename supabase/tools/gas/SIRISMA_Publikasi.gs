/**
 * SIRISMA — Publikasi Fetcher v2. GAS di akun OFFICIAL geodesi@ugm.ac.id (MyDTGD v2.0, 7 Des 2026)
 * ---------------------------------------------------------------------------------------------
 * Menggantikan "Publikasi Fetcher Geodesi UGM" (akun pribadi; API key Elsevier & SerpApi tertulis di kode; hasil ke
 * spreadsheet "Database Publikasi Geodesi" → Data Studio). Sekarang:
 *   daftar dosen + ID peneliti diambil dari Supabase (SIRISMA → Kinerja Publikasi → Sumber data, diatur superadmin)
 *   → per dosen ambil karya sejak "tahun mulai" (default: tahun lalu) dari:
 *        1. Scopus API      (opsional, Script Property SCOPUS_KEY): semua jenis dokumen (artikel, conference paper, book,
 *                           book chapter), kuartil dari CiteScore persentil, h-index & sitasi penulis.
 *        2. OpenAlex        (gratis, tanpa key): jurnal nasional/internasional, prosiding, buku, bab buku. ID OpenAlex dosen
 *                           ditemukan otomatis lewat DOI karya Scopus/SINTA (bisa dikoreksi superadmin).
 *        3. SINTA           (scraping profil): skor SINTA, tab Garuda (akreditasi S1–S6), tab Buku (ISBN), tab Scopus
 *                           (kuartil, dipakai bila SCOPUS_KEY kosong).
 *        4. Google Scholar  (opsional, SERPAPI_KEY): 1 permintaan per dosen per bulan (urut terbaru), h-index & i10.
 *   → kirim per dosen ke gerbang.pub_terima (database menggabungkan duplikat lintas sumber: DOI → EID → OpenAlex → judul).
 *   Artikel SIRISMA yang sudah Published digabung otomatis di dashboard (tidak perlu di-fetch).
 *
 * Batas 6 menit GAS: proses berhenti di ±4,5 menit, menyimpan posisi, lalu melanjutkan sendiri (pemicu sekali jalan).
 * Pemicu: bulanan (tanggal 1, 02.00 WIB) + cekPermintaan tiap 15 menit (tombol "Ambil data sekarang" di SIRISMA).
 *
 * PASANG (sekali, login sebagai geodesi@ugm.ac.id):
 *   a. script.google.com → New project "SIRISMA Publikasi" → tempel file ini.
 *   b. Project Settings → Time zone (GMT+07:00) Jakarta. Script Properties:
 *        SUPABASE_URL   https://gijdcrfrdhohenujudgc.supabase.co
 *        SUPABASE_KEY   sb_publishable_…     (publishable key — sama dengan js/mydtgd-auth.js)
 *        PUB_TOKEN      pub_…                (SIRISMA → Kinerja Publikasi → Sumber data → Buat token; superadmin)
 *        SCOPUS_KEY     (opsional) API key Elsevier BARU dari dev.elsevier.com, didaftarkan dengan akun official.
 *                       Key lama di GAS pribadi sudah terbuka di kode → cabut (revoke) di dev.elsevier.com.
 *        SCOPUS_INSTTOKEN (opsional) bila UGM memberi institutional token.
 *        SERPAPI_KEY    (opsional) key SerpApi BARU; key lama terbuka di kode → ganti (Regenerate) di serpapi.com.
 *        KONTAK_EMAIL   geodesi@ugm.ac.id    (dikirim ke OpenAlex sebagai "polite pool")
 *   c. Jalankan cekKoneksi() → izinkan akses. Log menampilkan status tiap sumber.
 *   d. Jalankan pasangPemicu().
 *   e. Jalankan jalankanSekarang() untuk pengambilan pertama (atau isiUlangSejak(2021) untuk mengisi 5 tahun ke belakang).
 *   f. Setelah berjalan: hapus pemicu & arsipkan project lama di akun pribadi; spreadsheet lama dijadikan arsip read-only.
 */
var VERSI = 'sirisma-publikasi-gas-1.0';
var BATAS_MS = 270000;                 // 4,5 menit per eksekusi (batas GAS 6 menit)
var JEDA_MS = 350;                     // jeda antar-permintaan ke sumber yang sama
var UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';
var ROR_UGM = '03ke6d638';
var SINTA = 'https://sinta.kemdiktisaintek.go.id';

/* ============================================================ util */
function prop_(k, wajib) {
  var v = PropertiesService.getScriptProperties().getProperty(k);
  if (wajib && !v) throw new Error('Script Property ' + k + ' belum diisi.');
  return v;
}
function setProp_(k, v) {
  var p = PropertiesService.getScriptProperties();
  if (v === null || v === undefined) p.deleteProperty(k); else p.setProperty(k, typeof v === 'string' ? v : JSON.stringify(v));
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
/** GET dengan coba ulang (429/5xx/putus) — mengembalikan {kode, teks}. */
function ambil_(url, headers, coba) {
  coba = coba || 3;
  var akhir = null;
  for (var i = 0; i < coba; i++) {
    try {
      var res = UrlFetchApp.fetch(url, { method: 'get', muteHttpExceptions: true, followRedirects: true, headers: headers || {} });
      var kode = res.getResponseCode();
      if (kode === 429 || kode >= 500) { akhir = { kode: kode, teks: res.getContentText() }; Utilities.sleep(2000 * (i + 1)); continue; }
      return { kode: kode, teks: res.getContentText() };
    } catch (e) {
      akhir = { kode: 0, teks: String(e) };
      Utilities.sleep(2000 * (i + 1));
    }
  }
  return akhir;
}
function json_(r) { try { return JSON.parse(r.teks); } catch (e) { return null; } }
function enc_(s) { return encodeURIComponent(s); }
function bersih_(s) {
  return String(s == null ? '' : s).replace(/<[^>]*>/g, ' ').replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').replace(/&#0?39;|&apos;/g, "'")
    .replace(/&quot;/g, '"').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/\s+/g, ' ').trim();
}
function sekarangMs_() { return new Date().getTime(); }
function tahunIni_() { return Number(Utilities.formatDate(new Date(), 'Asia/Jakarta', 'yyyy')); }
/** Token nama (huruf kecil, tanpa gelar) untuk mencocokkan penulis. */
function tokenNama_(nama) {
  return String(nama || '').toLowerCase().replace(/[^a-z\s]/g, ' ').split(/\s+/)
    .filter(function (w) { return w.length > 1 && ['dr', 'ir', 'prof', 'st', 'mt', 'msc', 'phd', 'eng', 'ipu'].indexOf(w) < 0; });
}
function namaCocok_(namaDosen, namaPenulis) {
  var a = tokenNama_(namaDosen), b = tokenNama_(namaPenulis);
  if (!a.length || !b.length) return false;
  var akhir = a[a.length - 1];
  var cocok = a.filter(function (w) { return b.indexOf(w) >= 0 || b.some(function (x) { return x.length === 1 && x === w[0]; }); }).length;
  return (b.indexOf(akhir) >= 0 && cocok >= Math.min(2, a.length)) || (a.length === 1 && b.indexOf(a[0]) >= 0);
}

/* ============================================================ klasifikasi */
var RE_PROS = /proceeding|prosiding|conference|konferensi|seminar|symposium|simposium|workshop|congress|kongres|forum ilmiah|\biop conf|\baip conf|\be3s\b|isprs|annals of the|archives of the photogrammetry|\bspie\b|lecture notes|\bfig\b/i;
var RE_NAS = /\b(jurnal|journal of indonesian|indonesia|indonesian|universitas|majalah|geoid|geomatika|bhumi|widya|ilmiah|nasional|teknik|institut teknologi|politeknik|sekolah tinggi|badan informasi)\b/i;
var RE_BUKU = /\bpress\b|penerbit|publishing|publisher|gramedia|deepublish|andi offset|\bbook\b|\bbuku\b/i;
function skalaDariNama_(nama, host) {
  var s = (nama || '') + ' ' + (host || '');
  return RE_NAS.test(s) && !/international|internasional/i.test(nama || '') ? 'nasional' : 'internasional';
}
function kuartil_(persentil) {
  if (persentil === null || persentil === undefined || isNaN(persentil)) return null;
  return persentil >= 75 ? 'q1' : persentil >= 50 ? 'q2' : persentil >= 25 ? 'q3' : 'q4';
}

/* ============================================================ 1. SCOPUS */
function scopusHeader_() {
  var h = { 'X-ELS-APIKey': prop_('SCOPUS_KEY', true), Accept: 'application/json' };
  var it = prop_('SCOPUS_INSTTOKEN');
  if (it) h['X-ELS-Insttoken'] = it;
  return h;
}
/** Persentil CiteScore tertinggi (tahun lengkap terakhir) per ISSN — disimpan di cache 6 jam. */
function persentilIssn_(issn) {
  if (!issn) return null;
  issn = String(issn).replace(/[^0-9Xx]/g, '').toUpperCase();
  if (issn.length !== 8) return null;
  var cache = CacheService.getScriptCache(), kunci = 'cs_' + issn, c = cache.get(kunci);
  if (c !== null) return c === '' ? null : Number(c);
  var r = ambil_('https://api.elsevier.com/content/serial/title/issn/' + issn + '?view=CITESCORE', scopusHeader_());
  Utilities.sleep(JEDA_MS);
  var p = null;
  if (r && r.kode === 200) {
    var j = json_(r);
    try {
      var info = j['serial-metadata-response'].entry[0].citeScoreYearInfoList.citeScoreYearInfo || [];
      var lengkap = info.filter(function (x) { return x['@status'] === 'Complete'; });
      var pilih = (lengkap.length ? lengkap : info).sort(function (a, b) { return Number(b['@year']) - Number(a['@year']); })[0];
      var ranks = pilih.citeScoreInformationList[0].citeScoreInfo[0].citeScoreSubjectRank || [];
      ranks.forEach(function (x) { var v = Number(x.percentile); if (!isNaN(v) && (p === null || v > p)) p = v; });
    } catch (e) {
      var m, re = /"percentile"\s*:\s*"?(\d+)"?/g;           // cadangan: pola lama
      while ((m = re.exec(r.teks)) !== null) { var v = Number(m[1]); if (p === null || v > p) p = v; }
    }
  }
  cache.put(kunci, p === null ? '' : String(p), 21600);
  return p;
}
function jenisScopus_(subtype, agg) {
  agg = String(agg || '').toLowerCase();
  if (subtype === 'cp' || agg.indexOf('conference') >= 0) return 'prosiding';
  if (subtype === 'ch') return 'bab_buku';
  if (subtype === 'bk') return 'buku';
  if (['ar', 're', 'le', 'ed', 'no', 'sh', 'dp', 'er', 'tb'].indexOf(subtype) >= 0) return agg.indexOf('book') >= 0 ? 'bab_buku' : 'jurnal';
  return null;      // er, ab, … lain dilewati
}
function ambilScopus_(d, tahun, paket) {
  (d.id_scopus || []).forEach(function (sid) {
    // metrik penulis
    var a = ambil_('https://api.elsevier.com/content/author/author_id/' + sid + '?view=ENHANCED', scopusHeader_());
    Utilities.sleep(JEDA_MS);
    if (a && a.kode === 200) {
      var aj = json_(a);
      try {
        var ar = aj['author-retrieval-response'][0], cd = ar.coredata || {};
        var hh = Number(ar['h-index']), dok = Number(cd['document-count']), sit = Number(cd['cited-by-count'] || cd['citation-count']);
        if (!isNaN(hh)) paket.metrik.scopus_h = Math.max(paket.metrik.scopus_h || 0, hh);
        if (!isNaN(dok)) paket.metrik.scopus_dokumen = (paket.metrik.scopus_dokumen || 0) + dok;
        if (!isNaN(sit)) paket.metrik.scopus_sitasi = (paket.metrik.scopus_sitasi || 0) + sit;
      } catch (e) { /* abaikan */ }
    } else if (a) {
      paket.galat.push('Scopus author ' + sid + ': HTTP ' + a.kode);
    }
    // karya sejak tahun mulai (25 per halaman)
    var mulai = 0, total = 1, n = 0;
    while (mulai < total && mulai < 500) {
      var q = 'AU-ID(' + sid + ') AND PUBYEAR > ' + (tahun - 1);
      var r = ambil_('https://api.elsevier.com/content/search/scopus?query=' + enc_(q) + '&count=25&start=' + mulai +
        '&field=' + enc_('eid,dc:title,prism:coverDate,prism:publicationName,prism:issn,prism:eIssn,prism:isbn,prism:doi,citedby-count,subtype,prism:aggregationType'), scopusHeader_());
      Utilities.sleep(JEDA_MS);
      if (!r || r.kode !== 200) { paket.galat.push('Scopus search ' + sid + ': HTTP ' + (r ? r.kode : 0)); break; }
      var sr = (json_(r) || {})['search-results'] || {};
      total = Number(sr['opensearch:totalResults'] || 0);
      var entri = (sr.entry || []).filter(function (e) { return e.eid; });
      entri.forEach(function (e) {
        var jenis = jenisScopus_(e.subtype, e['prism:aggregationType']);
        if (!jenis) return;
        var k = { sumber: 'scopus', judul: e['dc:title'], tanggal: e['prism:coverDate'], venue: e['prism:publicationName'],
          scopus_eid: e.eid, doi: e['prism:doi'] || null, sitasi: Number(e['citedby-count'] || 0), jenis: jenis,
          skala: 'internasional', issn: e['prism:issn'] || e['prism:eIssn'] || null,
          isbn: Array.isArray(e['prism:isbn']) ? (e['prism:isbn'][0] || {}).$ : null };
        if (jenis === 'jurnal') {
          var p = persentilIssn_(e['prism:issn']);
          if (p === null && e['prism:eIssn']) p = persentilIssn_(e['prism:eIssn']);
          k.peringkat = kuartil_(p) || 'non_q';
          k.top10 = p !== null && p >= 90;
        }
        paket.karya.push(k); n++;
      });
      if (!entri.length) break;
      mulai += 25;
    }
    paket.per_sumber.scopus = (paket.per_sumber.scopus || 0) + n;
  });
}

/* ============================================================ 2. OPENALEX */
function oaUrl_(path) {
  var mail = prop_('KONTAK_EMAIL') || 'geodesi@ugm.ac.id';
  return 'https://api.openalex.org/' + path + (path.indexOf('?') >= 0 ? '&' : '?') + 'mailto=' + enc_(mail);
}
/** Temukan ID OpenAlex dosen lewat DOI karyanya (Scopus/SINTA) — penulis yang namanya cocok. */
function temukanOpenAlex_(d, paket) {
  var tolak = d.openalex_tolak || [], ada = (d.id_openalex || []).slice();
  var dois = paket.karya.map(function (k) { return k.doi; }).filter(function (x) { return x; }).slice(0, 6);
  dois.forEach(function (doi) {
    var r = ambil_(oaUrl_('works/doi:' + enc_(String(doi).toLowerCase()) + '?select=id,authorships'));
    Utilities.sleep(150);
    var j = r && r.kode === 200 ? json_(r) : null;
    ((j && j.authorships) || []).forEach(function (au) {
      var a = au.author || {}, id = String(a.id || '').replace('https://openalex.org/', '');
      if (!/^A\d+$/.test(id) || tolak.indexOf(id) >= 0 || ada.indexOf(id) >= 0) return;
      if (namaCocok_(d.nama, a.display_name) || namaCocok_(d.nama, au.raw_author_name)) { ada.push(id); paket.openalex_ditemukan.push(id); }
    });
  });
  if (!ada.length) {        // tanpa DOI: cari nama + afiliasi UGM, terima hanya bila satu kandidat yang cocok
    var r2 = ambil_(oaUrl_('authors?search=' + enc_(d.nama) + '&filter=affiliations.institution.ror:' + ROR_UGM + '&per-page=10&select=id,display_name'));
    var j2 = r2 && r2.kode === 200 ? json_(r2) : null;
    var kand = ((j2 && j2.results) || []).filter(function (x) { return namaCocok_(d.nama, x.display_name); });
    if (kand.length === 1) {
      var id2 = String(kand[0].id).replace('https://openalex.org/', '');
      if (tolak.indexOf(id2) < 0) { ada.push(id2); paket.openalex_ditemukan.push(id2); }
    }
  }
  return ada;
}
function ambilOpenAlex_(d, tahun, paket) {
  var ids = temukanOpenAlex_(d, paket);
  if (!ids.length) { paket.galat.push('OpenAlex: ID penulis belum ditemukan untuk ' + d.nama + ' (isi manual di Sumber data).'); return; }
  var kursor = '*', n = 0, putaran = 0;
  var lewati = ['dataset', 'preprint', 'dissertation', 'paratext', 'peer-review', 'erratum', 'retraction', 'grant', 'supplementary-materials',
    'libguides', 'standard', 'report', 'other', 'reference-entry'];
  while (kursor && putaran < 10) {
    putaran++;
    var r = ambil_(oaUrl_('works?filter=' + enc_('authorships.author.id:' + ids.join('|') + ',from_publication_date:' + tahun + '-01-01') +
      '&select=id,doi,display_name,publication_year,publication_date,type,type_crossref,primary_location,cited_by_count&per-page=200&cursor=' + enc_(kursor)));
    Utilities.sleep(200);
    if (!r || r.kode !== 200) { paket.galat.push('OpenAlex works: HTTP ' + (r ? r.kode : 0)); break; }
    var j = json_(r) || {};
    (j.results || []).forEach(function (w) {
      var tipe = w.type || '', tc = w.type_crossref || '', loc = w.primary_location || {}, src = loc.source || {};
      if (lewati.indexOf(tipe) >= 0) return;
      if (src.type === 'repository' && tipe !== 'book') return;                    // Zenodo/arXiv/Figshare
      var jenis = tipe === 'book' ? 'buku'
        : tipe === 'book-chapter' && tc !== 'proceedings-article' ? 'bab_buku'
        : (tc === 'proceedings-article' || tipe === 'conference-paper' || src.type === 'conference' || RE_PROS.test(src.display_name || '')) ? 'prosiding'
        : 'jurnal';
      var k = { sumber: 'openalex', openalex_id: String(w.id || '').replace('https://openalex.org/', ''),
        doi: w.doi ? String(w.doi).replace(/^https?:\/\/doi\.org\//i, '') : null, judul: w.display_name, tahun: w.publication_year,
        tanggal: w.publication_date, jenis: jenis, venue: src.display_name || null, penerbit: src.host_organization_name || null,
        issn: src.issn_l || null, sitasi: w.cited_by_count || 0, url: loc.landing_page_url || null,
        skala: skalaDariNama_(src.display_name, src.host_organization_name) };
      if (k.url && !/^https?:\/\/[^\s<>"]+$/.test(k.url)) k.url = null;
      if (k.judul) { paket.karya.push(k); n++; }
    });
    kursor = j.meta && j.meta.next_cursor;
    if (!(j.results || []).length) break;
  }
  paket.per_sumber.openalex = (paket.per_sumber.openalex || 0) + n;
}

/* ============================================================ 3. SINTA */
function sintaGet_(path) {
  var r = ambil_(SINTA + path, { 'User-Agent': UA, Accept: 'text/html' }, 2);
  Utilities.sleep(800);
  return r;
}
/** Skor berlabel di profil SINTA (angka terakhir sebelum label). */
function skorBerlabel_(html, label) {
  var i = html.indexOf(label);
  if (i < 0) return null;
  var potong = bersih_(html.substring(Math.max(0, i - 260), i));
  var angka = potong.match(/[\d.,]+/g);
  if (!angka) return null;
  var v = Number(angka[angka.length - 1].replace(/[.,]/g, ''));
  return isNaN(v) ? null : v;
}
/** Daftar item publikasi di halaman profil SINTA (struktur ar-list-item). */
function itemSinta_(html) {
  var out = [];
  var blok = html.split(/class="ar-list-item/).slice(1);
  blok.forEach(function (b) {
    b = b.split(/class="ar-list-item|<\/section>|class="pagination/)[0];
    var tm = b.match(/class="ar-title"[^>]*>\s*(?:<[^>]+>\s*)*<a[^>]*?(?:href="([^"]*)")?[^>]*>([\s\S]*?)<\/a>/) ||
             b.match(/class="ar-title"[^>]*>([\s\S]*?)<\/div>/);
    if (!tm) return;
    var href = tm.length > 2 ? tm[1] : null, judul = bersih_(tm.length > 2 ? tm[2] : tm[1]);
    if (!judul || judul.length < 3) return;
    var meta = bersih_(b.replace(/class="ar-title"[\s\S]*?<\/div>/, ''));
    var ym = b.match(/class="ar-year"[^>]*>[\s\S]*?(\d{4})/) || meta.match(/\b(19[5-9]\d|20\d\d)\b(?!.*\b(19[5-9]\d|20\d\d)\b)/);
    var pub = b.match(/class="ar-pub"[^>]*>([\s\S]*?)<\/a>/);
    var akr = meta.match(/S(?:inta)?\s*([1-6])\b/i);
    var isbn = meta.match(/ISBN\s*:?\s*([0-9Xx][0-9Xx\-\s]{8,20}[0-9Xx])/i);
    var doi = (b.match(/(10\.\d{4,9}\/[^\s"<>&]+)/) || [])[1];
    var q = meta.match(/\bQ([1-4])\b/);
    out.push({ judul: judul, href: href && /^https?:\/\//.test(href) ? href : null, tahun: ym ? Number(ym[1]) : null,
      venue: pub ? bersih_(pub[1]) : null, akreditasi: akr ? Number(akr[1]) : null, isbn: isbn ? isbn[1].replace(/\s/g, '') : null,
      doi: doi ? doi.replace(/[.,;)]+$/, '') : null, kuartil: q ? Number(q[1]) : null, meta: meta });
  });
  return out;
}
function halamanSinta_(html) {
  var m = html.match(/Page\s+\d+\s+of\s+(\d+)/i);
  return m ? Number(m[1]) : 1;
}
function ambilSinta_(d, tahun, paket, pakaiScopusSinta) {
  var id = String(d.id_sinta).trim();
  var prof = sintaGet_('/authors/profile/' + id);
  if (!prof || prof.kode !== 200) { paket.galat.push('SINTA profil ' + id + ': HTTP ' + (prof ? prof.kode : 0)); return; }
  var html = prof.teks;
  var so = skorBerlabel_(html, 'SINTA Score Overall'), s3 = skorBerlabel_(html, 'SINTA Score 3Yr'),
      ao = skorBerlabel_(html, 'Affil Score'), a3 = skorBerlabel_(html, 'Affil Score 3Yr');
  if (so !== null) paket.metrik.sinta_overall = so;
  if (s3 !== null) paket.metrik.sinta_3yr = s3;
  if (ao !== null) paket.metrik.affil_overall = ao;
  if (a3 !== null) paket.metrik.affil_3yr = a3;

  var tab = [['garuda', 'sinta_garuda'], ['books', 'sinta_buku']];
  if (pakaiScopusSinta) tab.push(['scopus', 'sinta_scopus']);
  tab.forEach(function (t) {
    var n = 0, hal = 1, maks = 1;
    do {
      var r = sintaGet_('/authors/profile/' + id + '/?view=' + t[0] + (hal > 1 ? '&page=' + hal : ''));
      if (!r || r.kode !== 200) { paket.galat.push('SINTA ' + t[0] + ' ' + id + ': HTTP ' + (r ? r.kode : 0)); break; }
      if (hal === 1) maks = Math.min(halamanSinta_(r.teks), 15);
      var item = itemSinta_(r.teks), lama = 0;
      item.forEach(function (it) {
        if (it.tahun && it.tahun < tahun) { lama++; return; }
        var k = { sumber: t[1], judul: it.judul, tahun: it.tahun, venue: it.venue, doi: it.doi, url: it.href };
        if (t[0] === 'garuda') {
          k.jenis = RE_PROS.test(it.venue || '') ? 'prosiding' : 'jurnal';
          k.skala = 'nasional';
          if (k.jenis === 'jurnal' && it.akreditasi) k.peringkat = 's' + it.akreditasi;
        } else if (t[0] === 'books') {
          k.jenis = /chapter|bab buku/i.test(it.meta) ? 'bab_buku' : 'buku';
          k.isbn = it.isbn;
          k.kategori_buku = /ajar/i.test(it.meta) ? 'ajar' : /referensi|reference/i.test(it.meta) ? 'referensi' : /monogra/i.test(it.meta) ? 'monograf' : 'lainnya';
          k.penerbit = (it.meta.match(/(?:Penerbit|Publisher)\s*:?\s*([^|·]{3,120}?)(?:\s+ISBN|\s+\d{4}|$)/i) || [])[1] || it.venue;
          k.skala = /springer|elsevier|crc|wiley|routledge|taylor|igi global|nova|intech|cambridge|oxford/i.test(it.meta) ? 'internasional' : 'nasional';
        } else {
          k.jenis = RE_PROS.test(it.venue || '') ? 'prosiding' : 'jurnal';
          k.skala = 'internasional';
          if (k.jenis === 'jurnal') k.peringkat = it.kuartil ? 'q' + it.kuartil : 'non_q';
        }
        paket.karya.push(k); n++;
      });
      // daftar SINTA urut terbaru: bila seluruh item halaman ini lebih lama dari tahun mulai, berhenti
      if (item.length && lama === item.length) break;
      hal++;
    } while (hal <= maks);
    paket.per_sumber[t[1]] = (paket.per_sumber[t[1]] || 0) + n;
  });
}

/* ============================================================ 4. GOOGLE SCHOLAR (SerpApi) */
function ambilScholar_(d, tahun, paket) {
  var r = ambil_('https://serpapi.com/search.json?engine=google_scholar_author&author_id=' + enc_(d.id_scholar) +
    '&sort=pubdate&num=100&hl=en&api_key=' + enc_(prop_('SERPAPI_KEY', true)), {}, 2);
  if (!r || r.kode !== 200) { paket.galat.push('Scholar ' + d.id_scholar + ': HTTP ' + (r ? r.kode : 0)); return; }
  var j = json_(r) || {};
  if (j.error) { paket.galat.push('Scholar: ' + String(j.error).slice(0, 160)); return; }
  var tabel = (j.cited_by && j.cited_by.table) || [];
  tabel.forEach(function (row) {
    if (row.h_index) paket.metrik.scholar_h = Number(row.h_index.all);
    if (row.i10_index) paket.metrik.scholar_i10 = Number(row.i10_index.all);
    if (row.citations) paket.metrik.scholar_sitasi = Number(row.citations.all);
  });
  var n = 0;
  (j.articles || []).forEach(function (a) {
    var th = Number(a.year);
    if (!th || th < tahun || !a.title) return;
    var v = a.publication || '';
    if (!v || /^(universitas|university|universiti|institut)[^0-9]*(,\s*\d{4})?$/i.test(v.trim())) return;   // skripsi/tesis mahasiswa
    var jenis = RE_PROS.test(v) ? 'prosiding' : (RE_BUKU.test(v) && !/\d+\s*\(\d+\)/.test(v) ? 'buku' : 'jurnal');
    paket.karya.push({ sumber: 'scholar', judul: a.title, tahun: th, jenis: jenis, venue: v.replace(/,\s*\d{4}\s*$/, '').slice(0, 300),
      skala: skalaDariNama_(v), sitasi: (a.cited_by && a.cited_by.value) || 0, url: /^https?:\/\//.test(a.link || '') ? a.link : null });
    n++;
  });
  paket.per_sumber.scholar = (paket.per_sumber.scholar || 0) + n;
}

/* ============================================================ satu dosen */
function ambilDosen_(d, tahun) {
  var paket = { karya: [], metrik: {}, openalex_ditemukan: [], per_sumber: {}, galat: [] };
  var adaScopus = !!prop_('SCOPUS_KEY');
  var langkah = [
    ['Scopus', function () { if (adaScopus && (d.id_scopus || []).length) ambilScopus_(d, tahun, paket); }],
    ['SINTA', function () { if (d.id_sinta) ambilSinta_(d, tahun, paket, !adaScopus); }],
    ['OpenAlex', function () { ambilOpenAlex_(d, tahun, paket); }],
    ['Scholar', function () { if (prop_('SERPAPI_KEY') && d.id_scholar) ambilScholar_(d, tahun, paket); }]
  ];
  langkah.forEach(function (l) {
    try { l[1](); } catch (e) { paket.galat.push(l[0] + ' (' + (d.kode || d.nama) + '): ' + String(e && e.message || e).slice(0, 200)); }
  });
  paket.galat = paket.galat.map(function (g) { return (d.kode ? d.kode + ' · ' : '') + g; });
  return paket;
}

/* ============================================================ skor SINTA prodi */
function ambilProdi_(daftar) {
  var hasil = [];
  (daftar || []).forEach(function (p) {
    if (!p.url || p.url.indexOf(SINTA) !== 0) return;
    var r = sintaGet_(p.url.substring(SINTA.length));
    if (!r || r.kode !== 200) return;
    var so = skorBerlabel_(r.teks, 'SINTA Score Overall'), s3 = skorBerlabel_(r.teks, 'SINTA Score 3Yr');
    if (so) hasil.push({ id: p.id, skor_overall: so, skor_3yr: s3,
      produktivitas: skorBerlabel_(r.teks, 'Overall Productivity'), produktivitas_3yr: skorBerlabel_(r.teks, '3Yr Productivity') });
  });
  return hasil;
}

/* ============================================================ putaran (dapat dilanjutkan) */
function bacaState_() { var s = prop_('PUB_STATE'); try { return s ? JSON.parse(s) : null; } catch (e) { return null; } }
function hapusPemicu_(nama) {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === nama) ScriptApp.deleteTrigger(t); });
}
function mulai_(pemicu, tahunPaksa) {
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(5000)) { Logger.log('Putaran lain sedang berjalan.'); return 'sibuk'; }
  try {
    var st = bacaState_();
    if (st && sekarangMs_() - (st.diperbarui || 0) < 20 * 60000) { Logger.log('Putaran #' + st.log + ' masih berjalan.'); return 'sibuk'; }
    var cfg = rpc_('pub_dosen', { p_token: prop_('PUB_TOKEN', true), p_versi: VERSI });
    var tahun = Number(tahunPaksa || cfg.tahun_mulai || (tahunIni_() - 1));
    var log = rpc_('pub_mulai', { p_token: prop_('PUB_TOKEN', true), p_pemicu: pemicu, p_tahun_dari: tahun, p_versi: VERSI, p_total: cfg.dosen.length });
    st = { log: log, pemicu: pemicu, tahun: tahun, dosen: cfg.dosen, prodi: cfg.prodi, i: 0, prodiSelesai: false, galat: 0,
           mulai: sekarangMs_(), diperbarui: sekarangMs_() };
    setProp_('PUB_STATE', st);
    Logger.log('Putaran #' + log + ' (' + pemicu + ') mulai: ' + cfg.dosen.length + ' dosen, sejak ' + tahun);
  } finally { lock.releaseLock(); }
  return proses_();
}
function proses_() {
  var lock = LockService.getScriptLock();
  if (!lock.tryLock(5000)) return 'sibuk';
  var t0 = sekarangMs_(), st;
  try {
    st = bacaState_();
    if (!st) return 'tidak ada putaran';
    var token = prop_('PUB_TOKEN', true);
    while (st.i < st.dosen.length) {
      if (sekarangMs_() - t0 > BATAS_MS) return jadwalLanjut_(st);
      var d = st.dosen[st.i];
      var paket = ambilDosen_(d, st.tahun);
      try {
        var h = rpc_('pub_terima', { p_token: token, p_log: st.log, p_orang: d.orang_id, p_paket: paket });
        Logger.log((d.kode || d.nama) + ': ' + paket.karya.length + ' item → baru ' + h.baru + ', diperbarui ' + h.diperbarui +
          (paket.galat.length ? ' · ' + paket.galat.length + ' galat' : ''));
      } catch (e) {
        Logger.log('Gagal mengirim ' + (d.kode || d.nama) + ': ' + e);
        st.galat++;
      }
      st.galat += paket.galat.length ? 1 : 0;
      st.i++; st.diperbarui = sekarangMs_();
      setProp_('PUB_STATE', st);
    }
    if (!st.prodiSelesai) {
      if (sekarangMs_() - t0 > BATAS_MS - 60000) return jadwalLanjut_(st);
      try {
        var hp = ambilProdi_(st.prodi);
        var n = rpc_('pub_terima_prodi', { p_token: token, p_daftar: hp });
        Logger.log('Skor SINTA prodi diperbarui: ' + n);
      } catch (e) { Logger.log('Skor prodi gagal: ' + e); }
      st.prodiSelesai = true; setProp_('PUB_STATE', st);
    }
    var menit = Math.round((sekarangMs_() - st.mulai) / 60000);
    rpc_('pub_selesai', { p_token: token, p_log: st.log, p_status: st.galat ? 'sebagian' : 'selesai',
      p_catatan: st.dosen.length + ' dosen, sejak ' + st.tahun + ', ±' + menit + ' menit' + (st.galat ? ', ' + st.galat + ' dosen dengan galat sumber' : '') });
    setProp_('PUB_STATE', null);
    hapusPemicu_('lanjutkan');
    Logger.log('Putaran #' + st.log + ' selesai.');
    return 'selesai';
  } finally { lock.releaseLock(); }
}
function jadwalLanjut_(st) {
  st.diperbarui = sekarangMs_();
  setProp_('PUB_STATE', st);
  hapusPemicu_('lanjutkan');
  ScriptApp.newTrigger('lanjutkan').timeBased().after(60 * 1000).create();
  Logger.log('Batas waktu: dilanjutkan otomatis (dosen ' + st.i + '/' + st.dosen.length + ').');
  return 'lanjut';
}

/* ============================================================ titik masuk */
/** Pengambilan manual (tahun mulai dari pengaturan SIRISMA; default tahun lalu). */
function jalankanSekarang() { return mulai_('manual'); }
/** Isi ulang sejak tahun tertentu, mis. isiUlangSejak(2021) — sekali saja (lebih lama). */
function isiUlangSejak(tahun) { return mulai_('manual', tahun || 2021); }
/** Pemicu bulanan. */
function jalankanBulanan() { return mulai_('bulanan'); }
/** Pemicu lanjutan (dibuat otomatis saat batas waktu). */
function lanjutkan() { hapusPemicu_('lanjutkan'); return proses_(); }
/** Tiap 15 menit: tombol "Ambil data sekarang" di SIRISMA, atau melanjutkan putaran yang macet. */
function cekPermintaan() {
  var st = bacaState_();
  if (st) {
    if (sekarangMs_() - (st.diperbarui || 0) > 20 * 60000) { Logger.log('Melanjutkan putaran macet #' + st.log); return proses_(); }
    return 'berjalan';
  }
  var cfg = rpc_('pub_dosen', { p_token: prop_('PUB_TOKEN', true), p_versi: VERSI });
  if (cfg.diminta_at && !cfg.berjalan) return mulai_('permintaan');
  return 'tidak ada permintaan';
}
/** Pasang pemicu bulanan (tanggal 1, 02.00) + cek permintaan tiap 15 menit. */
function pasangPemicu() {
  ['jalankanBulanan', 'cekPermintaan', 'lanjutkan'].forEach(hapusPemicu_);
  ScriptApp.newTrigger('jalankanBulanan').timeBased().onMonthDay(1).atHour(2).inTimezone('Asia/Jakarta').create();
  ScriptApp.newTrigger('cekPermintaan').timeBased().everyMinutes(15).create();
  Logger.log('Pemicu terpasang: bulanan (tgl 1, 02.00 WIB) + cekPermintaan tiap 15 menit.');
}
/** Batalkan putaran yang sedang berjalan (mis. setelah mengubah pengaturan). */
function batalkanPutaran() {
  var st = bacaState_();
  if (st) { try { rpc_('pub_selesai', { p_token: prop_('PUB_TOKEN', true), p_log: st.log, p_status: 'gagal', p_catatan: 'Dibatalkan manual dari GAS.' }); } catch (e) { /* abaikan */ } }
  setProp_('PUB_STATE', null); hapusPemicu_('lanjutkan');
  Logger.log('Putaran dibatalkan.');
}
/** Cek koneksi semua sumber tanpa menulis apa pun. */
function cekKoneksi() {
  var cfg = rpc_('pub_dosen', { p_token: prop_('PUB_TOKEN', true), p_versi: VERSI });
  Logger.log('Supabase OK: ' + cfg.dosen.length + ' dosen aktif, tahun mulai ' + cfg.tahun_mulai + ', ' + cfg.prodi.length + ' prodi pembanding.');
  var oa = ambil_(oaUrl_('works?per-page=1&filter=institutions.ror:' + ROR_UGM));
  Logger.log('OpenAlex: ' + (oa && oa.kode === 200 ? 'OK' : 'GAGAL ' + (oa ? oa.kode : 0)));
  var d = cfg.dosen.filter(function (x) { return x.id_sinta; })[0];
  if (d) { var s = sintaGet_('/authors/profile/' + d.id_sinta); Logger.log('SINTA: ' + (s && s.kode === 200 ? 'OK (skor ' + skorBerlabel_(s.teks, 'SINTA Score Overall') + ')' : 'GAGAL ' + (s ? s.kode : 0))); }
  if (prop_('SCOPUS_KEY')) {
    var sc = ambil_('https://api.elsevier.com/content/search/scopus?query=' + enc_('AF-ID(60069380)') + '&count=1', scopusHeader_());
    Logger.log('Scopus: ' + (sc && sc.kode === 200 ? 'OK' : 'GAGAL ' + (sc ? sc.kode + ' ' + String(sc.teks).slice(0, 120) : 0)));
  } else Logger.log('Scopus: SCOPUS_KEY kosong → kuartil diambil dari tab Scopus di SINTA.');
  Logger.log('Scholar: ' + (prop_('SERPAPI_KEY') ? 'SERPAPI_KEY terisi' : 'tidak dipakai (SERPAPI_KEY kosong)'));
  return 'ok';
}
/** Uji satu dosen tanpa menulis ke database (lihat Log): ujiSatuDosen('CLV'). */
function ujiSatuDosen(kode) {
  var cfg = rpc_('pub_dosen', { p_token: prop_('PUB_TOKEN', true), p_versi: VERSI });
  var d = cfg.dosen.filter(function (x) { return x.kode === (kode || 'CLV'); })[0];
  if (!d) throw new Error('Kode dosen tidak ditemukan: ' + kode);
  var p = ambilDosen_(d, Number(cfg.tahun_mulai));
  Logger.log(JSON.stringify({ per_sumber: p.per_sumber, metrik: p.metrik, openalex_ditemukan: p.openalex_ditemukan, galat: p.galat }));
  p.karya.slice(0, 40).forEach(function (k) { Logger.log([k.sumber, k.tahun, k.jenis, k.skala, k.peringkat || '', k.judul].join(' | ')); });
  return p.karya.length + ' item';
}
