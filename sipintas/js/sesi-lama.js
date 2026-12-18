/* ==========================================================================
   SIPINTAS — jembatan sesi untuk MODUL LAMA (tesis, disertasi, KK, KP, PRGG)
   Modul lama membaca sessionStorage "user" (dulu diisi login.html SIPINTAS).
   Login SIPINTAS sudah dihapus; objek "user" kini dibentuk dari sesi portal
   MyDTGD (login tunggal). Bila tidak ada sesi → kembali ke portal untuk masuk.
   Catatan: modul lama masih memakai spreadsheet; keamanan penuh baru berlaku
   setelah modul tersebut dimigrasikan ke Supabase seperti SIPINTAS Skripsi.
   ========================================================================== */
(function () {
  "use strict";
  var LABEL = { superadmin: "Superadmin", dosen: "Dosen", tendik: "Tendik", mahasiswa: "Mahasiswa", thl: "THL", tamu: "Tamu" };
  var src = document.currentScript && document.currentScript.src;
  var portal = src ? new URL("../../", src).href : "../";

  function dariPortal() {
    try {
      var s = JSON.parse(sessionStorage.getItem("mydtgd.portal.session") || "null");
      if (s && s.email && s.exp && s.exp * 1000 > Date.now()) {
        return { email: s.email, nama: s.fullName || s.name || s.email, status: LABEL[s.role] || "Pengguna", picture: s.picture || "" };
      }
    } catch (e) { /* abaikan */ }
    return null;
  }
  function dariSso() {
    try {
      var s = JSON.parse(localStorage.getItem("mydtgd.sb.session") || "null");
      var u = s && s.user;
      if (u && u.email && s.refresh_token) {
        var m = u.user_metadata || {};
        return { email: u.email, nama: m.full_name || m.name || u.email, status: "Pengguna", picture: m.avatar_url || m.picture || "" };
      }
    } catch (e) { /* abaikan */ }
    return null;
  }

  var user = null;
  try { user = JSON.parse(sessionStorage.getItem("user") || "null"); } catch (e) { user = null; }
  if (!user || !user.email) {
    user = dariPortal() || dariSso();
    if (user) sessionStorage.setItem("user", JSON.stringify(user));
  }
  if (!user) {
    var here = location.href.indexOf(portal) === 0 ? "./" + location.href.slice(portal.length) : "./sipintas/lama.html";
    location.replace(portal + "?next=" + encodeURIComponent(here.split("#")[0].split("?")[0]));
  }
  window.__sesiLama = user;
})();
