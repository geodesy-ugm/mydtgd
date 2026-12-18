/* ==========================================================================
   MyDTGD v2.0 — Sesi tunggal (SSO) berbasis Supabase Auth
   --------------------------------------------------------------------------
   Dipakai portal (index.html) dan semua aplikasi di origin yang sama
   (mis. ./sipintas/). Login hanya terjadi di portal: tombol Google → id_token →
   supabase.auth.signInWithIdToken (dengan nonce). Sesi Supabase disimpan di
   localStorage origin ini sehingga aplikasi lain langsung ikut masuk.

   Yang ada di file ini aman berada di browser:
     - Project URL & publishable key (akses dibatasi Row Level Security).
   JANGAN PERNAH menaruh secret key / service_role key / password database di sini.
   Butuh: js/vendor/supabase-2.119.1.js dimuat lebih dulu.
   ========================================================================== */
(function () {
  "use strict";

  const SUPABASE_URL = "https://gijdcrfrdhohenujudgc.supabase.co";
  const SUPABASE_KEY = "sb_publishable_X1TjT-eOsfOA1haM3RhjiA_PNWqfCOc";
  const STORAGE_KEY = "mydtgd.sb.session";

  if (!window.supabase || !window.supabase.createClient) {
    console.error("[MyDTGD] supabase-js belum dimuat.");
    return;
  }

  const db = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, storageKey: STORAGE_KEY },
  });

  /** Lokasi portal relatif terhadap halaman aktif (portal = folder induk aplikasi). */
  function portalBase() {
    const s = document.currentScript && document.currentScript.src;
    // file ini ada di <portal>/js/mydtgd-auth.js → portal = dua tingkat di atas file
    return s ? new URL("../", s).href : new URL("./", location.href).href;
  }
  const PORTAL = portalBase();

  /** Nonce acak; Google menerima hash SHA-256 (hex), Supabase menerima nilai mentahnya. */
  async function buatNonce() {
    const bytes = crypto.getRandomValues(new Uint8Array(32));
    const raw = btoa(String.fromCharCode(...bytes)).replace(/[^a-zA-Z0-9]/g, "").slice(0, 40);
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(raw));
    const hashed = Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, "0")).join("");
    return { raw, hashed };
  }

  async function masuk(idToken, rawNonce) {
    const { data, error } = await db.auth.signInWithIdToken({ provider: "google", token: idToken, nonce: rawNonce });
    return { session: data && data.session, error };
  }

  async function sesi() {
    const { data } = await db.auth.getSession();
    return (data && data.session) || null;
  }

  async function keluar() {
    try { await db.auth.signOut({ scope: "local" }); } catch (_) { /* abaikan */ }
  }

  /** URL portal dengan parameter kembali (hanya path relatif di origin yang sama). */
  function urlPortal(kembaliKe) {
    const u = new URL(PORTAL);
    if (kembaliKe) u.searchParams.set("next", kembaliKe);
    return u.href;
  }

  /**
   * Dipanggil aplikasi: pastikan sudah masuk; bila belum, arahkan ke portal
   * lalu kembali ke halaman ini setelah login.
   */
  async function wajibMasuk() {
    const s = await sesi();
    if (s) return s;
    const rel = location.href.replace(PORTAL, "./");
    location.replace(urlPortal(rel));
    return new Promise(() => {}); // berhenti di sini sampai halaman berpindah
  }

  /** Validasi nilai ?next= agar tidak bisa dipakai mengarahkan ke situs lain. */
  function nextAman(v) {
    if (!v || typeof v !== "string") return null;
    if (!/^\.\/[A-Za-z0-9_\-./]*(\?[A-Za-z0-9_=&%\-.]*)?(#[A-Za-z0-9_\-/=&.%]*)?$/.test(v)) return null;
    if (v.includes("..") || v.includes("//")) return null;
    return new URL(v, PORTAL).href;
  }

  window.MyDTGD = Object.assign(window.MyDTGD || {}, {
    db, PORTAL, buatNonce, masuk, sesi, keluar, urlPortal, wajibMasuk, nextAman,
  });
})();
