// Uji GAS SIRISMA_Publikasi.gs di Node: Supabase → emulator PostgREST (pgrest_mini, port 8787) lewat curl (sinkron);
// Scopus / OpenAlex / SINTA / SerpApi → respons tiruan (fixture) di bawah. Dipanggil oleh uji_gas_publikasi.sh.
//   node uji_gas_publikasi.js <file .gs> <token> <perintah JS> [props JSON tambahan]
const fs = require("fs"), vm = require("vm"), { execFileSync } = require("child_process");
const kode = fs.readFileSync(process.argv[2], "utf8");
const token = process.argv[3];
const perintah = process.argv[4] || "jalankanSekarang()";
const fileProps = "/tmp/gas_pub_props.json";
const props = Object.assign({ SUPABASE_URL: "http://localhost:8787", SUPABASE_KEY: "sb_publishable_uji", PUB_TOKEN: token,
  SCOPUS_KEY: "kunci-uji", SERPAPI_KEY: "serp-uji", KONTAK_EMAIL: "geodesi@ugm.ac.id" },
  fs.existsSync(fileProps) ? JSON.parse(fs.readFileSync(fileProps, "utf8")) : {}, JSON.parse(process.argv[5] || "{}"));
const fileTrig = "/tmp/gas_pub_trig.json";
let pemicu = fs.existsSync(fileTrig) ? JSON.parse(fs.readFileSync(fileTrig, "utf8")) : [];
const panggilan = [];
const TH = new Date().getFullYear();

/* ---------------------------------------------------------------- fixture */
const SINTA_PROFIL = `<html><body><div class="stat-num">1.234</div><div class="stat-text">SINTA Score Overall</div>
<div class="stat-num">321</div><div class="stat-text">SINTA Score 3Yr</div><div class="stat-num">1.234</div><div class="stat-text">Affil Score</div>
<div class="stat-num">300</div><div class="stat-text">Affil Score 3Yr</div></body></html>`;
const SINTA_GARUDA = `<div class="pagination-text"><small>Page 1 of 3 | Total Records : 25</small></div>
<div class="ar-list-item mb-5"><div class="ar-title"><a href="https://garuda.kemdikbud.go.id/documents/detail/1" target="_blank">Pemetaan Batas Desa Dengan Drone di Sleman Tahun ${TH}</a></div>
<div class="ar-meta"><a href="#!" class="ar-pub">Jurnal Geodesi Indonesia</a> <a href="#!" class="ar-sinta"> Accred : Sinta 2</a></div>
<div class="ar-meta"><a href="#!" class="ar-year"><i class="el el-calendar"></i> ${TH}</a> <a href="#!" class="ar-cited">0 cited</a> <a href="https://doi.org/10.22146/jgi.${TH}.1" class="ar-doi">DOI: 10.22146/jgi.${TH}.1</a></div></div>
<div class="ar-list-item mb-5"><div class="ar-title"><a href="#!">Seminar Kebumian Nasional Kajian Deformasi</a></div>
<div class="ar-meta"><a href="#!" class="ar-pub">Prosiding Seminar Nasional Geomatika</a></div><div class="ar-meta"><a class="ar-year">${TH}</a></div></div>
<div class="ar-list-item mb-5"><div class="ar-title"><a href="#!">Karya Lama Sekali Yang Tidak Diambil</a></div>
<div class="ar-meta"><a href="#!" class="ar-pub">Jurnal Lama</a> Sinta 4</div><div class="ar-meta"><a class="ar-year">2015</a></div></div>`;
const SINTA_GARUDA_2 = `<div class="ar-list-item mb-5"><div class="ar-title"><a href="#!">Karya Halaman Dua Yang Sudah Lama</a></div>
<div class="ar-meta"><a class="ar-pub">Jurnal Lama</a></div><div class="ar-meta"><a class="ar-year">2014</a></div></div>`;
const SINTA_BUKU = `<div class="ar-list-item mb-5"><div class="ar-title"><a href="#!">Fotogrametri Digital untuk Pemetaan Skala Besar</a></div>
<div class="ar-meta"><a href="#!" class="ar-pub">Gadjah Mada University Press</a> Kategori : Buku Referensi</div>
<div class="ar-meta"><a class="ar-year"><i class="el el-calendar"></i> ${TH}</a> <a class="ar-pub">ISBN : 978-623-359-001-2</a></div></div>`;
const PROFIL_PRODI = `<div class="stat-num">10.900</div><div class="stat-text">SINTA Score Overall</div><div class="stat-num">2.600</div><div class="stat-text">SINTA Score 3Yr</div>`;

function fixture(url) {
  const u = decodeURIComponent(url);
  if (/api\.elsevier\.com\/content\/author/.test(u)) return [200, { "author-retrieval-response": [{ "h-index": "7", coredata: { "document-count": "30", "cited-by-count": "250" } }] }];
  if (/api\.elsevier\.com\/content\/search\/scopus/.test(u)) {
    const mulai = Number((u.match(/start=(\d+)/) || [])[1] || 0);
    if (mulai > 0) return [200, { "search-results": { "opensearch:totalResults": "3", entry: [] } }];
    return [200, { "search-results": { "opensearch:totalResults": "3", entry: [
      { eid: "2-s2.0-900000001", "dc:title": "CASCADE-3D: A GUI-Driven Framework for Automated 3D Building Model Reconstruction", "prism:coverDate": `${TH}-02-01`,
        "prism:publicationName": "IEEE Journal of Selected Topics in Applied Earth Observations and Remote Sensing", "prism:issn": "19391404",
        "prism:doi": "10.1109/JSTARS.2026.3663677", "citedby-count": "3", subtype: "ar", "prism:aggregationType": "Journal" },
      { eid: "2-s2.0-900000002", "dc:title": "Point Cloud Classification for LoD2 City Models", "prism:coverDate": `${TH}-05-10`,
        "prism:publicationName": "ISPRS Annals of the Photogrammetry, Remote Sensing and Spatial Information Sciences", "prism:issn": "21949042",
        "prism:doi": "10.5194/isprs-annals-x-1-2026-1", "citedby-count": "0", subtype: "cp", "prism:aggregationType": "Conference Proceeding" },
      { eid: "2-s2.0-900000003", "dc:title": "Digital Twins for Land Administration", "prism:coverDate": `${TH}-09-01`,
        "prism:publicationName": "Lecture Notes in Geoinformation and Cartography", "citedby-count": "1", subtype: "ch", "prism:aggregationType": "Book Series" },
    ] } }];
  }
  if (/serial\/title\/issn\/19391404/.test(u)) return [200, { "serial-metadata-response": { entry: [{ citeScoreYearInfoList: { citeScoreYearInfo: [
    { "@year": String(TH), "@status": "In-Progress", citeScoreInformationList: [{ citeScoreInfo: [{ citeScoreSubjectRank: [{ percentile: "99" }] }] }] },
    { "@year": String(TH - 1), "@status": "Complete", citeScoreInformationList: [{ citeScoreInfo: [{ citeScoreSubjectRank: [{ percentile: "60" }, { percentile: "91" }] }] }] },
  ] } }] } }];
  if (/serial\/title\/issn/.test(u)) return [404, { "service-error": {} }];
  if (/api\.openalex\.org\/works\/doi:/.test(u)) return [200, { id: "https://openalex.org/W1", authorships: [
    { author: { id: "https://openalex.org/A5000000001", display_name: "Calvin Wijaya" }, raw_author_name: "Calvin Wijaya" },
    { author: { id: "https://openalex.org/A5000000002", display_name: "Trias Aditya" }, raw_author_name: "T. Aditya" },
    { author: { id: "https://openalex.org/A5000000003", display_name: "Somebody Else" }, raw_author_name: "S. Else" }] }];
  if (/api\.openalex\.org\/authors\?/.test(u)) return [200, { results: [] }];
  if (/api\.openalex\.org\/works\?/.test(u)) {
    if (/cursor=CUR2/.test(u)) return [200, { meta: { next_cursor: null }, results: [] }];
    return [200, { meta: { next_cursor: "CUR2" }, results: [
      { id: "https://openalex.org/W11", doi: "https://doi.org/10.1109/jstars.2026.3663677", display_name: "CASCADE-3D: A GUI-Driven Framework for Automated 3D Building Model Reconstruction",
        publication_year: TH, publication_date: `${TH}-01-01`, type: "article", type_crossref: "journal-article", cited_by_count: 4,
        primary_location: { landing_page_url: "https://doi.org/10.1109/jstars.2026.3663677", source: { display_name: "IEEE JSTARS", type: "journal", host_organization_name: "IEEE" } } },
      { id: "https://openalex.org/W12", doi: "https://doi.org/10.31292/wb.v6i1.253", display_name: "Penataan dan rekonstruksi batas bidang tanah PTSL menggunakan metode block adjustment",
        publication_year: TH, publication_date: `${TH}-04-16`, type: "article", type_crossref: "journal-article", cited_by_count: 0,
        primary_location: { source: { display_name: "Widya Bhumi", type: "journal", host_organization_name: "Sekolah Tinggi Pertanahan Nasional" } } },
      { id: "https://openalex.org/W13", doi: "https://doi.org/10.1007/978-3-032-42081-7_11", display_name: "Redeveloping the Queen of the East: A Spatio-Temporal 3D Web Map",
        publication_year: TH, publication_date: `${TH}-10-18`, type: "book-chapter", type_crossref: "proceedings-article", cited_by_count: 0,
        primary_location: { source: { display_name: "Lecture notes in computer science", type: "book series", host_organization_name: "Springer" } } },
      { id: "https://openalex.org/W14", doi: "https://doi.org/10.6084/m9.figshare.1", display_name: "Data Paper dataset", publication_year: TH,
        type: "dataset", primary_location: { source: { display_name: "Figshare", type: "repository" } } },
      { id: "https://openalex.org/W15", doi: "https://doi.org/10.5281/zenodo.1", display_name: "Bridging Physical and Digital Cadastres with Pix2Land", publication_year: TH,
        type: "article", primary_location: { source: { display_name: "Zenodo", type: "repository" } } },
      { id: "https://openalex.org/W16", doi: null, display_name: "3D Cadastre Handbook for Indonesia", publication_year: TH, type: "book",
        primary_location: { source: null } },
    ] }];
  }
  if (/sinta\.kemdiktisaintek\.go\.id\/authors\/profile\/\d+\/\?view=garuda&page=2/.test(u)) return [200, SINTA_GARUDA_2];
  if (/sinta\.kemdiktisaintek\.go\.id\/authors\/profile\/\d+\/\?view=garuda/.test(u)) return [200, SINTA_GARUDA];
  if (/sinta\.kemdiktisaintek\.go\.id\/authors\/profile\/\d+\/\?view=books/.test(u)) return [200, SINTA_BUKU];
  if (/sinta\.kemdiktisaintek\.go\.id\/authors\/profile\/\d+\/\?view=scopus/.test(u)) return [200, "<div></div>"];
  if (/sinta\.kemdiktisaintek\.go\.id\/authors\/profile\/\d+$/.test(u)) return [200, SINTA_PROFIL];
  if (/sinta\.kemdiktisaintek\.go\.id\/departments\/profile/.test(u)) return [200, PROFIL_PRODI];
  if (/serpapi\.com/.test(u)) return [200, { cited_by: { table: [{ citations: { all: 900 } }, { h_index: { all: 12 } }, { i10_index: { all: 14 } }] },
    articles: [
      { title: "Analisis Ketelitian Data LiDAR Skripsi Mahasiswa", publication: "Universitas Gadjah Mada, " + TH, year: String(TH) },
      { title: "CASCADE-3D: A GUI-Driven Framework for Automated 3D Building Model Reconstruction", publication: "IEEE Journal of Selected Topics …, " + TH, year: String(TH), cited_by: { value: 5 } },
      { title: "Evaluation of Google Earth Engine Embedding Dataset for Remote Sensing", publication: "Geomatika 32 (1), 1-10, " + TH, year: String(TH) },
      { title: "Karya Scholar Lama", publication: "Jurnal Lama 1 (1), 2018", year: "2018" }] }];
  return [404, "tidak ada fixture: " + u];
}

/* ---------------------------------------------------------------- GAS tiruan */
const cache = {};
const ctx = {
  console, JSON, Date, String, Math, Number, Array, Object, isNaN, encodeURIComponent, decodeURIComponent,
  PropertiesService: { getScriptProperties: () => ({
    getProperty: (k) => (props[k] === undefined ? null : props[k]),
    setProperty: (k, v) => { props[k] = String(v); },
    deleteProperty: (k) => { delete props[k]; },
  }) },
  CacheService: { getScriptCache: () => ({ get: (k) => (k in cache ? cache[k] : null), put: (k, v) => { cache[k] = v; } }) },
  LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock: () => {} }) },
  Logger: { log: (x) => console.log("LOG", x) },
  Utilities: { sleep: () => {}, formatDate: (d, tz, f) => String(d.getFullYear()) },
  ScriptApp: {
    getProjectTriggers: () => pemicu.map((p) => ({ getHandlerFunction: () => p.fn, _id: p.id })),
    deleteTrigger: (t) => { pemicu = pemicu.filter((p) => p.id !== t._id); },
    newTrigger: (fn) => {
      const p = { fn, id: Math.random().toString(36).slice(2) };
      const b = { timeBased: () => b, after: (ms) => { p.after = ms; return b; }, onMonthDay: (d) => { p.hari = d; return b; }, atHour: (h) => { p.jam = h; return b; },
        inTimezone: () => b, everyMinutes: (m) => { p.menit = m; return b; }, create: () => { pemicu.push(p); return p; } };
      return b;
    },
  },
  UrlFetchApp: { fetch: (url, o) => {
    panggilan.push(url.replace(/api_key=[^&]+/, "api_key=***"));
    if (url.startsWith("http://localhost:8787")) {
      const args = ["-s", "--noproxy", "*", "-o", "/tmp/gas_body", "-w", "%{http_code}", "-X", "POST", url, "-H", "Content-Type: application/json"];
      Object.entries(o.headers).forEach(([k, v]) => args.push("-H", `${k}: ${v}`));
      args.push("--data-binary", o.payload);
      const kodeHttp = Number(execFileSync("curl", args).toString());
      const isi = fs.readFileSync("/tmp/gas_body", "utf8");
      return { getResponseCode: () => kodeHttp, getContentText: () => isi };
    }
    if (/elsevier/.test(url) && o.headers["X-ELS-APIKey"] !== "kunci-uji") throw new Error("header Scopus salah");
    const [k, isi] = fixture(url);
    return { getResponseCode: () => k, getContentText: () => (typeof isi === "string" ? isi : JSON.stringify(isi)) };
  } },
};
vm.createContext(ctx);
vm.runInContext(kode, ctx);
let hasil;
try { hasil = vm.runInContext(perintah, ctx); } catch (e) { hasil = "GALAT " + e.message; }
console.log("HASIL " + hasil);
console.log("PEMICU " + JSON.stringify(pemicu.map((p) => p.fn + (p.menit ? "/" + p.menit + "m" : "") + (p.hari ? "/tgl" + p.hari + "@" + p.jam : "") + (p.after ? "/+" + p.after : ""))));
console.log("PANGGILAN " + JSON.stringify(panggilan.filter((u) => !u.startsWith("http://localhost"))));
fs.writeFileSync(fileProps, JSON.stringify(Object.fromEntries(Object.entries(props).filter(([k]) => k === "PUB_STATE"))));
fs.writeFileSync(fileTrig, JSON.stringify(pemicu));
