/* SIGMA v2 — halaman publik berhenti berlangganan (tanpa login).
   ?t=<token> dari tautan email mode Personal → satu klik; tanpa token → isi alamat email.
   Memanggil gerbang.sigma_berhenti (anon). Email tidak pernah ditampilkan utuh. */
(function () {
  "use strict";
  const $ = (s) => document.querySelector(s);
  document.addEventListener("DOMContentLoaded", () => {
    const token = new URLSearchParams(location.search).get("t") || "";
    const pakaiToken = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(token);
    if (pakaiToken) {
      $("#fieldEmail").hidden = true;
      $("#desk").textContent = "Klik tombol di bawah untuk berhenti menerima broadcast/newsletter Departemen Teknik Geodesi FT UGM ke alamat email yang menerima tautan ini.";
    }
    const tampilHasil = (ok, teks) => {
      const el = $("#hasil");
      el.hidden = false;
      el.className = "notice " + (ok ? "ok" : "bad");
      el.style.marginTop = "16px";
      el.textContent = teks;
    };
    $("#form").addEventListener("submit", async (e) => {
      e.preventDefault();
      const email = $("#email").value.trim();
      if (!pakaiToken && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { tampilHasil(false, "Masukkan alamat email yang valid."); return; }
      if (!window.MyDTGD || !window.MyDTGD.db) { tampilHasil(false, "Halaman gagal dimuat. Periksa koneksi lalu muat ulang."); return; }
      const btn = $("#btn");
      btn.disabled = true; btn.textContent = "Memproses…";
      try {
        const { data, error } = await window.MyDTGD.db.schema("gerbang").rpc("sigma_berhenti", { p_kunci: pakaiToken ? token : email, p_alasan: $("#alasan").value || null });
        if (error) throw error;
        $("#form").hidden = true;
        $("#judul").textContent = "Anda sudah berhenti berlangganan";
        $("#desk").textContent = "";
        tampilHasil(true, `Alamat ${data.email} tidak akan dikirimi newsletter lagi. Bila ini keliru, hubungi geodesi@ugm.ac.id.`);
      } catch (err) {
        tampilHasil(false, (err && err.message) || "Gagal memproses. Coba lagi nanti.");
        btn.disabled = false; btn.textContent = "Ya, berhenti berlangganan";
      }
    });
  });
})();
