// Uji GAS SIGMA_Pengirim.gs di Node: UrlFetchApp → emulator PostgREST (pgrest_mini, port 8787) lewat curl (sinkron),
// MailApp tiruan (alamat berisi "tolak" menolak, kuota terbatas). Dipanggil oleh uji_gas_sigma.sh.
const fs = require("fs"), vm = require("vm"), { execFileSync } = require("child_process");
const kode = fs.readFileSync(process.argv[2], "utf8");
const token = process.argv[3];
const terkirim = [];
let kuota = Number(process.argv[4] || 1000);
const props = { SUPABASE_URL: "http://localhost:8787", SUPABASE_KEY: "sb_publishable_uji", SIGMA_TOKEN: token };
const ctx = {
  console, JSON, Date, String, Math, Number,
  PropertiesService: { getScriptProperties: () => ({ getProperty: (k) => props[k] || null }) },
  LockService: { getScriptLock: () => ({ tryLock: () => true, releaseLock: () => {} }) },
  Logger: { log: (x) => console.log("LOG", x) },
  UrlFetchApp: { fetch: (url, o) => {
    const args = ["-s", "--noproxy", "*", "-o", "/tmp/gas_body", "-w", "%{http_code}", "-X", "POST", url, "-H", "Content-Type: application/json"];
    Object.entries(o.headers).forEach(([k, v]) => args.push("-H", `${k}: ${v}`));
    args.push("--data-binary", o.payload);
    const kodeHttp = Number(execFileSync("curl", args).toString());
    const isi = fs.readFileSync("/tmp/gas_body", "utf8");
    return { getResponseCode: () => kodeHttp, getContentText: () => isi };
  } },
  MailApp: {
    getRemainingDailyQuota: () => kuota,
    sendEmail: (o) => {
      const semua = [o.to, ...(o.bcc ? o.bcc.split(",") : [])].filter((x) => x && !x.startsWith("noreply"));
      if (semua.some((x) => x.includes("tolak"))) throw new Error("Invalid email: " + semua.find((x) => x.includes("tolak")));
      kuota -= Math.max(1, semua.length);
      terkirim.push({ to: o.to, bcc: o.bcc || "", subjek: o.subject, nama: (o.htmlBody.match(/Yth\. ([^,<]+)/) || [])[1], berhenti: (o.htmlBody.match(/berhenti\.html[^"]*/) || [])[0] });
    },
  },
};
vm.createContext(ctx);
vm.runInContext(kode, ctx);
console.log("HASIL", vm.runInContext("prosesAntrean()", ctx));
console.log("TERKIRIM " + JSON.stringify(terkirim));
console.log("KUOTA " + kuota);
