/* ==========================================================================
   Pesan Ruang v2 — Agenda Kegiatan Kantor DTGD (MyDTGD v2.0, 23 Nov 2026)
   * Tanpa login: agenda tampil (layar TV kantor pengajaran). Tombol "Masuk" → portal MyDTGD lalu kembali ke sini.
   * Sudah masuk di portal: sesi Supabase di localStorage origin yang sama → otomatis masuk (tanpa login lagi).
   * Dosen & tendik: pesan, ubah & hapus pesanan sendiri. Admin (dwi.sapto@) & superadmin: semua agenda + Kelola.
   * Semua aturan (bentrok, H-3 untuk ≥ 5 jam, kapasitas, CC) diperiksa di database (RPC pesanruang.*).
   ========================================================================== */
(function () {
  "use strict";
  const { BULAN, HARI, esc, pad, iso, dariIso, tambahHari, seninDari, bulanKey, tglPanjang, tglPendek, menit, warna, pesanError, rpc, Agenda, gabung, ringkasRuang } = window.PR;
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];

  /* ---------------------------------------------------------------- state */
  const st = {
    ref: null,            // {ruang, pengaturan, lab, hari_ini}
    me: null,             // hasil saya() bila masuk
    sesi: null,
    mode: null,           // null | "pengguna" (pratinjau admin sebagai dosen/tendik)
    kontak: null,
    viewDate: new Date(),
    selected: new Date(),
    tampilan: "harian",   // harian | mingguan
    sorotSaya: false,
    filter: null,         // array kode ruang aktif (null = semua)
    listMode: "weekly",
    listAnchor: new Date(),
    libur: {},
    sibuk: false,
  };
  st.viewDate = new Date(st.selected.getFullYear(), st.selected.getMonth(), 1);
  const bolehPesan = () => !!(st.me && st.me.boleh_pesan);
  const isAdmin = () => !!(st.me && st.me.admin) && !st.mode;
  const isSuper = () => !!(st.me && st.me.superadmin) && !st.mode;
  const bolehUbah = (x) => (st.mode ? !!x.saya : !!x.ubah);
  const ruangAktif = () => {
    const r = st.ref ? st.ref.ruang : [];
    return st.filter ? r.filter((x) => st.filter.includes(x.kode)) : r;
  };
  const kap = (r) => (r.kapasitas == null ? "Area fleksibel" : `${r.kapasitas} orang`);
  const urutanRuang = () => new Map((st.ref ? st.ref.ruang : []).map((r, i) => [r.kode, i]));

  /* ---------------------------------------------------------------- umum */
  function toast(msg, type = "") {
    const t = document.createElement("div");
    t.className = "toast " + type; t.setAttribute("role", "status"); t.textContent = msg;
    $("#toastZone").append(t);
    setTimeout(() => t.remove(), type === "bad" ? 7000 : 4000);
  }
  function bukaModal(el) { el.classList.add("buka"); document.body.classList.add("modal-open"); }
  function tutupModal(el) { el.classList.remove("buka"); if (!$$(".modal.buka").length) document.body.classList.remove("modal-open"); }
  const adaModal = () => !!$$(".modal.buka").length || (window.Swal && Swal.isVisible());
  function swalErr(judul, e) { return Swal.fire({ icon: "error", title: judul, text: pesanError(e), confirmButtonColor: "#1b5fd1" }); }
  function inisial(n) { return String(n || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((x) => x[0]).join("").toUpperCase(); }

  function bulanTerlihat() {
    const k = new Set([bulanKey(st.viewDate), bulanKey(st.selected)]);
    const sen = seninDari(st.selected);
    k.add(bulanKey(sen)); k.add(bulanKey(tambahHari(sen, 6)));
    const mv = new Date(st.viewDate.getFullYear(), st.viewDate.getMonth(), 0);   // akhir bulan sebelumnya (garis periodik)
    k.add(bulanKey(mv)); k.add(bulanKey(new Date(st.viewDate.getFullYear(), st.viewDate.getMonth() + 1, 1)));
    return [...k];
  }
  async function pastikanData(tambahan = [], paksa = false) {
    try { await Agenda.muat(bulanTerlihat().concat(tambahan), paksa); }
    catch (e) { toast("Gagal memuat agenda: " + pesanError(e), "bad"); }
  }
  function loading(on) { $("#tableLoading").classList.toggle("hidden", !on); if (on) $("#tableLoading").style.width = $("#agendaTable").scrollWidth + "px"; }

  async function segarkan(paksa = false) {
    loading(true);
    await pastikanData([], paksa);
    renderKalender();
    renderTabel();
    loading(false);
  }

  /* ---------------------------------------------------------------- header & pengguna */
  function renderHeader() {
    const masuk = !!st.sesi;
    $("#btnMasuk").hidden = masuk;
    $("#btnMasuk").href = MyDTGD.urlPortal("./pesanruang/");
    $("#userMenu").hidden = !masuk;
    const bar = $("#statusBar");
    if (!masuk) {
      bar.hidden = false; bar.className = "status-bar";
      bar.innerHTML = `<span>Anda melihat agenda tanpa masuk. Masuk lewat portal MyDTGD (akun SSO UGM dosen/tendik) untuk memesan ruang.</span>
        <a class="btn-mini primer" href="${esc(MyDTGD.urlPortal("./pesanruang/"))}">Masuk untuk memesan</a>`;
    } else if (!bolehPesan()) {
      bar.hidden = false; bar.className = "status-bar warn";
      bar.innerHTML = `<span>Akun <strong>${esc(st.sesi.user.email)}</strong> tidak memiliki akses memesan ruang (khusus dosen & tendik terdaftar). Anda tetap dapat melihat agenda.</span>`;
    } else bar.hidden = true;
    if (!masuk) return;
    const u = st.sesi.user, meta = u.user_metadata || {};
    const nama = (st.me && st.me.nama) || meta.full_name || u.email;
    $("#userName").textContent = nama.split(" ")[0];
    $("#userFull").textContent = (st.me && st.me.nama_gelar) || nama;
    $("#userEmail").textContent = u.email;
    const av = $("#userAvatar"), url = meta.avatar_url || meta.picture;
    if (url && /^https:\/\//.test(url)) av.style.backgroundImage = `url("${url.replace(/"/g, "")}")`; else av.textContent = inisial(nama);
    const chips = [];
    if (st.me && st.me.superadmin) chips.push(["Superadmin", "gold"]);
    else if (st.me && st.me.admin) chips.push(["Admin Pesan Ruang", "gold"]);
    ((st.me && st.me.jenis) || []).forEach((j) => chips.push([j.charAt(0).toUpperCase() + j.slice(1), ""]));
    if (st.me && !st.me.boleh_pesan) chips.push(["Hanya melihat", "dim"]);
    $("#userRoles").innerHTML = chips.map(([t, c]) => `<span class="badge ${c}">${esc(t)}</span>`).join("");
  }
  function terapkanMode() {
    const bisa = !!(st.me && st.me.admin);
    $("#btnLihatPengguna").hidden = !bisa || !!st.mode;
    $("#btnLihatAdmin").hidden = !st.mode;
    $("#modeBanner").hidden = !st.mode;
    $("#btnKelola").hidden = !isAdmin();
    $("#btnOkupansi").hidden = !(st.me && st.me.okupansi) || !!st.mode;      // khusus yang diberi akses Okupansi Ruang (Pengguna & Akses)
    $("#btnJadwal").hidden = !(st.me && st.me.jadwal) || !!st.mode;          // khusus pengelola jadwal (admin Pesan Ruang biasa tidak melihatnya)
    $("#groupPemilik").hidden = !isAdmin();
    $("#labelSabtu").hidden = !isAdmin();
    $("#openModal").classList.toggle("disabled", !bolehPesan());
    $("#btnMyBooking").classList.toggle("disabled", !st.sesi);
  }
  function gantiMode(m) {
    st.mode = m && st.me && st.me.admin ? m : null;
    try { st.mode ? sessionStorage.setItem("pesanruang.tampilan", st.mode) : sessionStorage.removeItem("pesanruang.tampilan"); } catch (_) { /* abaikan */ }
    $("#userDropdown").hidden = true;
    terapkanMode();
    renderTabel();
    toast(st.mode ? "Pratinjau tampilan dosen/tendik aktif." : "Kembali ke tampilan admin.");
  }

  /* ---------------------------------------------------------------- kalender */
  function renderKalender() {
    const y = st.viewDate.getFullYear(), m = st.viewDate.getMonth();
    $("#currentMonthLabel").textContent = `${BULAN[m]} ${y}`;
    const awal = new Date(y, m, 1).getDay(), jml = new Date(y, m + 1, 0).getDate();
    const hariIni = iso(new Date()), pilih = iso(st.selected);
    const semua = Agenda.semua();
    const adaTgl = new Set(semua.map((x) => x.tanggal));
    const periodik = semua.filter((x) => x.tipe === "periodik" && x.seri_id);
    const periodikTgl = new Set(periodik.map((x) => x.seri_id + "|" + x.tanggal));
    let html = `<div class="calendar-grid">` + ["M", "S", "S", "R", "K", "J", "S"].map((d) => `<small><b>${d}</b></small>`).join("");
    for (let i = 0; i < awal; i++) html += "<div></div>";
    const libur = [], ringkasPeriodik = new Map();
    for (let d = 1; d <= jml; d++) {
      const t = `${y}-${pad(m + 1)}-${pad(d)}`;
      const nl = window.PR.namaLibur(st.libur, t);
      if (nl) libur.push(`${d} ${BULAN[m]}: ${nl}`);
      let garis = "";
      periodik.filter((x) => x.tanggal === t).forEach((x) => {
        const kemarin = periodikTgl.has(x.seri_id + "|" + iso(tambahHari(dariIso(t), -1)));
        const besok = periodikTgl.has(x.seri_id + "|" + iso(tambahHari(dariIso(t), 1)));
        garis += `<div class="periodik-line ${kemarin ? "" : "periodik-start"} ${besok ? "" : "periodik-end"}" title="${esc(x.acara)}"></div>`;
        if (!ringkasPeriodik.has(x.seri_id)) ringkasPeriodik.set(x.seri_id, x.acara);
      });
      const kls = ["cal-day", t === pilih ? "cal-selected" : "", t === hariIni ? "cal-today" : "", nl ? "cal-holiday" : ""].join(" ");
      html += `<button type="button" class="${kls}" data-tgl="${t}" title="${esc(nl || "")}" aria-label="${tglPanjang(dariIso(t))}${adaTgl.has(t) ? ", ada agenda" : ""}">
        ${garis}${d}${adaTgl.has(t) ? '<span class="cal-dot"></span>' : ""}</button>`;
    }
    $("#calendar-ui").innerHTML = html + "</div>";
    $$("#calendar-ui .cal-day").forEach((b) => (b.onclick = () => pilihTanggal(dariIso(b.dataset.tgl))));
    $("#holiday-info").hidden = !libur.length;
    $("#holiday-list").innerHTML = libur.map((t) => `<li>${esc(t)}</li>`).join("");
    $("#periodik-info").hidden = !ringkasPeriodik.size;
    $("#periodik-list").innerHTML = [...new Set(ringkasPeriodik.values())].map((t) => `<li>${esc(t)}</li>`).join("");
  }
  async function pilihTanggal(d, pindahBulan = true) {
    st.selected = new Date(d.getFullYear(), d.getMonth(), d.getDate());
    st.ikutHariIni = iso(st.selected) === iso(new Date());
    if (pindahBulan) st.viewDate = new Date(d.getFullYear(), d.getMonth(), 1);
    await segarkan();
  }

  /* ---------------------------------------------------------------- tabel harian */
  let tip = null;
  function elTip() { if (!tip) { tip = document.createElement("div"); tip.className = "tooltip-content"; tip.setAttribute("role", "tooltip"); document.body.append(tip); } return tip; }
  function tampilTip(e, x, c) {
    const t = elTip();
    t.style.borderLeft = `5px solid ${c}`;
    t.innerHTML = `<div class="tt-judul">Detail Kegiatan</div><div><b>Acara:</b> ${esc(x.acara)}</div><div><b>Waktu:</b> ${esc(x.mulai)} – ${esc(x.selesai)}</div>
      <div><b>Ruang:</b> ${esc(x.ruang)}</div><div><b>PIC:</b> ${esc(x.pic)}</div><div><b>Peserta:</b> ${x.peserta != null ? esc(x.peserta) + " orang" : "-"}</div>${x.diundang ? '<div style="color:#b7791f;font-weight:800">★ Anda diundang</div>' : ""}
      <div class="tt-kaki">*Klik untuk detail${bolehUbah(x) ? "/ubah" : ""}</div>`;
    let lx = e.clientX + 20, ly = e.clientY + 20;
    if (lx + 280 > innerWidth) lx = e.clientX - 290;
    if (ly + 190 > innerHeight) ly = e.clientY - 190;
    t.style.left = lx + "px"; t.style.top = ly + "px";
  }
  function sembunyiTip() { if (tip) { tip.style.left = "-1000px"; tip.style.top = "-1000px"; } }

  const jamBaris = () => {
    const p = st.ref.pengaturan, a = Math.floor(menit(p.jam_buka) / 60), b = Math.ceil(menit(p.jam_tutup) / 60);
    const out = []; for (let h = a; h < b; h++) out.push(h); return out;
  };

  function renderTabel() {
    if (!st.ref) return;
    sembunyiTip();
    const judul = st.tampilan === "mingguan"
      ? `Jadwal Penggunaan Ruang DTGD — Minggu ${tglPendek(seninDari(st.selected))} s/d ${tglPendek(tambahHari(seninDari(st.selected), 6))}`
      : `Jadwal Penggunaan Ruang DTGD — ${tglPanjang(st.selected)}`;
    $("#tableTitleDynamic").textContent = judul;
    if (st.tampilan === "mingguan") { renderMingguan(); tataBlok(); } else renderHarian();
    renderAgendaHari();
    setTimeout(updateTimeMarker, 80);
  }

  function renderHarian() {
    const ruang = ruangAktif(), jam = jamBaris();
    $("#agendaTable thead tr").innerHTML = `<th>Jam</th>` + ruang.map((r) => `<th data-r="${esc(r.kode)}"><div class="th-ruang">${esc(r.nama)}</div><div class="th-kap">${esc(kap(r))}</div></th>`).join("");
    $("#tableBody").innerHTML = jam.map((h) => `<tr class="baris-jam"><td class="jam-col">${pad(h)}:00</td>` + ruang.map(() => "<td></td>").join("") + "</tr>").join("");
    tataBlok();
  }

  /* Blok agenda harian diletakkan menurut menit sebenarnya (mis. 13:50–15:30 = 1 jam 40 menit, sesuai SKS 50 menit),
     di lapisan di atas tabel — bukan per sel jam — sehingga satu agenda selalu satu blok utuh. Agenda yang tumpang-tindih
     di ruang yang sama (mis. "Lainnya", atau bentrok data lama) dibagi berdampingan. */
  function tataBlok() {
    const wrap = $("#tableWrapper"), table = $("#agendaTable");
    let lapis = $("#lapisAgenda");
    if (!lapis) { lapis = document.createElement("div"); lapis.id = "lapisAgenda"; lapis.className = "lapis-agenda"; wrap.append(lapis); }
    lapis.replaceChildren();
    if (st.tampilan !== "harian" || !st.ref) return;
    const baris = $$("#tableBody tr.baris-jam");
    if (!baris.length) return;
    const jam = jamBaris(), awal = jam[0] * 60, akhir = (jam[jam.length - 1] + 1) * 60;
    const y = (m) => {                                   // menit → piksel (mengikuti tinggi tiap baris)
      const v = Math.min(Math.max(m, awal), akhir) - awal, i = Math.min(Math.floor(v / 60), baris.length - 1);
      return table.offsetTop + baris[i].offsetTop + ((v - i * 60) / 60) * baris[i].offsetHeight;
    };
    const kolom = {};
    $$("#agendaTable thead th[data-r]").forEach((th) => { kolom[th.dataset.r] = { x: table.offsetLeft + th.offsetLeft, w: th.offsetWidth }; });
    const rapat = table.classList.contains("tight-layout");
    const perRuang = {};
    Agenda.tanggal(iso(st.selected)).forEach((x) => { if (kolom[x.ruang]) (perRuang[x.ruang] = perRuang[x.ruang] || []).push(x); });
    Object.entries(perRuang).forEach(([kode, daftar]) => {
      daftar.sort((p, q) => menit(p.mulai) - menit(q.mulai) || menit(q.selesai) - menit(p.selesai));
      // kelompok tumpang-tindih → lajur
      let grup = [], ujung = -1;
      const selesaikan = () => {
        const lajur = [];
        grup.forEach((x) => {
          let i = lajur.findIndex((akhirLajur) => akhirLajur <= menit(x.mulai));
          if (i < 0) { i = lajur.length; lajur.push(0); }
          lajur[i] = menit(x.selesai); x._lajur = i;
        });
        grup.forEach((x) => (x._nLajur = lajur.length));
        grup = [];
      };
      daftar.forEach((x) => { if (menit(x.mulai) >= ujung && grup.length) selesaikan(); grup.push(x); ujung = Math.max(ujung, menit(x.selesai)); });
      if (grup.length) selesaikan();
      const k = kolom[kode];
      daftar.forEach((x) => {
        const y1 = y(menit(x.mulai)), y2 = y(menit(x.selesai)), tinggi = Math.max(y2 - y1 - 2, 14);
        const lebarLajur = (k.w - 4) / x._nLajur;
        const el = document.createElement("div");
        let c = warna(x), op = "1";
        if (st.sorotSaya) { if (x.saya) c = "#1b5fd1"; else if (x.diundang) c = "#b7791f"; else { c = "#cbd5e1"; op = ".5"; } }
        el.className = "ab" + (x.bentrok_lama ? " bentrok-lama" : "") + (x.saya && st.sesi ? " sendiri" : "") + (x.diundang ? " diundang" : "");
        Object.assign(el.style, { left: `${k.x + 2 + x._lajur * lebarLajur}px`, top: `${y1 + 1}px`, width: `${lebarLajur - (x._nLajur > 1 ? 2 : 0)}px`,
          height: `${tinggi}px`, backgroundColor: c, opacity: op });
        const kecil = !rapat && tinggi >= 44;
        const baris = Math.max(1, Math.floor((tinggi - 8 - (kecil ? 12 : 0)) / (rapat ? 10 : 11)));
        el.innerHTML = `<strong style="-webkit-line-clamp:${baris}">${esc(x.acara)}</strong>` +
          (kecil ? `<small>${esc(x.mulai)}–${esc(x.selesai)} · ${esc(x.pic)}</small>` : "");
        el.tabIndex = 0; el.setAttribute("role", "button");
        el.setAttribute("aria-label", `${x.acara}, ${x.mulai}–${x.selesai}, ${x.ruang}${x.diundang ? ", Anda diundang" : ""}`);
        el.onmousemove = (e) => tampilTip(e, x, c);
        el.onmouseleave = sembunyiTip;
        el.onclick = (e) => { e.stopPropagation(); sembunyiTip(); bukaDetail(x); };
        el.onkeydown = (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); bukaDetail(x); } };
        lapis.append(el);
      });
    });
  }

  /* Panel "Agenda hari ini / tanggal terpilih" di kartu kanan */
  function renderAgendaHari() {
    const t = iso(st.selected), hariIni = iso(new Date()) === t, now = new Date(), m = now.getHours() * 60 + now.getMinutes();
    const urutan = urutanRuang();
    const rows = gabung(Agenda.tanggal(t), urutan).sort((a, b) => menit(a.mulai) - menit(b.mulai) || (urutan.get(a.ruang) ?? 999) - (urutan.get(b.ruang) ?? 999));
    $("#ahJudul").textContent = hariIni ? "Agenda hari ini" : `Agenda ${tglPendek(st.selected)}`;
    $("#ahJumlah").textContent = `${rows.length} agenda`;
    const ul = $("#ahList");
    if (!rows.length) { ul.innerHTML = `<li class="ah-kosong">Belum ada agenda pada tanggal ini.</li>`; return; }
    ul.innerHTML = rows.map((x, i) => {
      const status = hariIni ? (menit(x.selesai) <= m ? " lewat" : menit(x.mulai) <= m ? " berlangsung" : "") : "";
      return `<li><button type="button" class="ah-item${status}" data-i="${i}">
        <span class="ah-jam">${esc(x.mulai)}–${esc(x.selesai)}</span><span class="ah-ruang" title="${esc(x.ruang_list.join(", "))}">${esc(x.ruang_teks)}</span>
        <span class="ah-acara">${x.ruang_list.length > 1 ? `<i class="ah-tanda ruang">${x.ruang_list.length} ruang</i>` : ""}${x.saya && st.sesi ? '<i class="ah-tanda saya">Saya</i>' : x.diundang ? '<i class="ah-tanda undangan">Diundang</i>' : ""}${esc(x.acara)}</span></button></li>`;
    }).join("");
    $$(".ah-item", ul).forEach((b) => (b.onclick = () => { const g = rows[Number(b.dataset.i)]; bukaDetail(g.items.find((x) => x.saya || x.ubah) || g.items[0]); }));
  }

  function renderMingguan() {
    const ruang = ruangAktif(), sen = seninDari(st.selected);
    $("#agendaTable thead tr").innerHTML = `<th class="time-column">Hari</th>` + ruang.map((r) => `<th><div class="th-ruang">${esc(r.nama)}</div><div class="th-kap">${esc(kap(r))}</div></th>`).join("");
    const tb = $("#tableBody");
    tb.innerHTML = "";
    for (let i = 0; i < 7; i++) {
      const d = tambahHari(sen, i), t = iso(d);
      const tr = document.createElement("tr");
      tr.className = "weekly-row" + (d.getDay() === 0 || d.getDay() === 6 ? " akhir-pekan" : "");
      tr.innerHTML = `<td class="time-column"><div class="day-name">${HARI[d.getDay()]}</div><div class="hour-label">${pad(d.getDate())}/${pad(d.getMonth() + 1)}</div></td>`;
      const hari = Agenda.tanggal(t);
      ruang.forEach((r) => {
        const td = document.createElement("td");
        td.className = "weekly-cell";
        const isi = hari.filter((x) => x.ruang === r.kode).sort((a, b) => menit(a.mulai) - menit(b.mulai));
        if (isi.length) {
          const b = document.createElement("div");
          const punyaSaya = isi.some((x) => x.saya || x.diundang);
          b.className = "agenda-block agenda-start agenda-end";
          b.style.backgroundColor = st.sorotSaya ? (punyaSaya ? "#1b5fd1" : "#cbd5e1") : (isi.length > 3 ? "#0b1f3a" : "#1b5fd1");
          b.innerHTML = `<span>TERISI (${isi.length})</span>`;
          b.title = isi.map((x) => `${x.mulai}–${x.selesai} ${x.acara}`).join("\n");
          b.tabIndex = 0; b.setAttribute("role", "button");
          b.setAttribute("aria-label", `${r.nama} ${tglPanjang(d)}: ${isi.length} agenda. Buka tampilan harian.`);
          const buka = () => { st.tampilan = "harian"; $("#textToggleView").textContent = "View per Minggu"; $("#btnToggleLayout").hidden = false; terapkanLebar(); pilihTanggal(d); };
          b.onclick = buka; b.onkeydown = (e) => { if (e.key === "Enter") buka(); };
          td.append(b);
        }
        tr.append(td);
      });
      tb.append(tr);
    }
  }

  function updateTimeMarker() {
    const lama = $("#time-marker"); if (lama) lama.remove();
    const now = new Date();
    if (st.tampilan !== "harian" || iso(st.selected) !== iso(now) || !st.ref) return;
    const jam = jamBaris(), jNow = now.getHours() + now.getMinutes() / 60;
    if (jNow < jam[0] || jNow >= jam[jam.length - 1] + 1) return;
    const baris = $$("#tableBody tr")[Math.floor(jNow - jam[0])];
    if (!baris) return;
    const wrap = $("#tableWrapper"), rr = baris.getBoundingClientRect(), wr = wrap.getBoundingClientRect();
    const m = document.createElement("div");
    m.id = "time-marker"; m.className = "time-marker";
    m.style.top = `${rr.top - wr.top + wrap.scrollTop + (now.getMinutes() / 60) * baris.offsetHeight}px`;
    m.style.width = `${$("#agendaTable").scrollWidth}px`;
    wrap.append(m);
  }

  /* ---------------------------------------------------------------- detail, ubah, hapus */
  function opsiJam(sel, pilihan) {
    const p = st.ref.pengaturan, a = Math.floor(menit(p.jam_buka) / 60), b = Math.floor(menit(p.jam_tutup) / 60);
    let h = ""; for (let j = a; j <= b; j++) h += `<option value="${pad(j)}"${pad(j) === pilihan ? " selected" : ""}>${pad(j)}</option>`;
    sel.innerHTML = h;
  }
  function opsiMenit(sel, pilihan) {
    const l = Number(st.ref.pengaturan.langkah_menit) || 5;
    let h = ""; for (let m = 0; m < 60; m += l) h += `<option value="${pad(m)}"${pad(m) === pilihan ? " selected" : ""}>${pad(m)}</option>`;
    sel.innerHTML = h;
  }
  function opsiRuang(sel, pilihan, termasukNonaktif) {
    const r = st.ref.ruang.slice();
    if (termasukNonaktif && pilihan && !r.some((x) => x.kode === pilihan)) r.push({ kode: pilihan, nama: pilihan + " (nonaktif)", kapasitas: null });
    sel.innerHTML = (pilihan ? "" : `<option value="" disabled selected>Pilih Ruangan</option>`) +
      r.map((x) => `<option value="${esc(x.kode)}"${x.kode === pilihan ? " selected" : ""}>${esc(x.nama)} (${esc(x.kapasitas == null ? "Lobby, Parkir, dll" : "Kapasitas: " + x.kapasitas)})</option>`).join("");
  }
  function tampilBentrok(hasil) {
    const daftar = (hasil.bentrok || []).map((b) => `<li><strong>${esc(tglPanjang(dariIso(b.tanggal)))}</strong>, ${esc(b.mulai)}–${esc(b.selesai)} · ${esc(b.ruang)}<br><span style="color:#64748b">${esc(b.acara)} (PIC: ${esc(b.pic)})</span></li>`).join("");
    return Swal.fire({ icon: "error", title: "Jadwal Bentrok!", confirmButtonColor: "#c53030",
      html: `<div style="text-align:left">Ruangan sudah terisi pada jam tersebut:<ul style="margin:10px 0 0;padding-left:18px;line-height:1.5">${daftar}</ul></div>` });
  }
  function pingGas() {
    const u = st.ref && st.ref.pengaturan.gas_url;
    if (u) fetch(u, { method: "POST", mode: "no-cors", body: JSON.stringify({ aksi: "proses" }) }).catch(() => {});
  }
  async function kontak() {
    if (!st.kontak && bolehPesan()) { try { st.kontak = await rpc("kontak"); } catch (e) { st.kontak = []; toast("Daftar dosen/tendik gagal dimuat: " + pesanError(e), "bad"); } }
    return st.kontak || [];
  }

  /* ---------------------------------------------------------------- pemilih peserta / undangan (tag) */
  const LABEL_TAG = { dosen: "Seluruh Dosen", tendik: "Seluruh Tendik" };
  function htmlPemilih(id) {
    const labs = st.ref.lab || [];
    return `<div class="pp" id="${id}">
      <div class="pp-baris"><label class="cek"><input type="checkbox" data-pp="dosen"> Seluruh Dosen</label>
        <label class="cek"><input type="checkbox" data-pp="tendik"> Seluruh Tendik</label></div>
      ${labs.length ? `<div class="pp-sub">Dosen per lab</div><div class="pp-lab">${labs.map((l) => `<label class="cek"><input type="checkbox" data-pp="lab" value="${esc(l)}"> ${esc(l)}</label>`).join("")}</div>` : ""}
      <div class="pp-sub">Perorangan (dosen/tendik)</div>
      <div class="pp-orang"><input type="text" class="pp-cari" list="${id}-daftar" placeholder="Ketik nama atau email, lalu Enter…" autocomplete="off">
        <button type="button" class="btn-mini pp-tambah">Tambah</button><datalist id="${id}-daftar"></datalist></div>
      <div class="pp-chips" aria-live="polite"></div></div>`;
  }
  async function pasangPemilih(id, awal) {
    const box = document.getElementById(id), k = await kontak();
    const peta = new Map(k.map((c) => [c.email, c]));
    const dipilih = new Map();
    box.querySelector("datalist").innerHTML = k.map((c) => `<option value="${esc(c.nama)} — ${esc(c.email)}"></option>`).join("");
    const gambar = () => {
      box.querySelector(".pp-chips").innerHTML = [...dipilih.values()].map((c) =>
        `<span class="pp-chip">${esc(c.nama)}<button type="button" data-hapus="${esc(c.email)}" aria-label="Hapus ${esc(c.nama)}">×</button></span>`).join("");
      box.querySelectorAll("[data-hapus]").forEach((b) => (b.onclick = () => { dipilih.delete(b.dataset.hapus); gambar(); }));
    };
    const tambah = () => {
      const inp = box.querySelector(".pp-cari"), v = inp.value.trim().toLowerCase();
      if (!v) return;
      const m = v.match(/[^\s—]+@[^\s—]+/);
      const c = (m && peta.get(m[0])) || k.find((z) => z.nama.toLowerCase() === v) || (k.filter((z) => z.nama.toLowerCase().includes(v)).length === 1 && k.find((z) => z.nama.toLowerCase().includes(v)));
      if (!c) { toast("Nama/email tidak ditemukan di daftar dosen/tendik.", "bad"); return; }
      dipilih.set(c.email, c); inp.value = ""; gambar();
    };
    box.querySelector(".pp-tambah").onclick = tambah;
    box.querySelector(".pp-cari").onkeydown = (e) => { if (e.key === "Enter") { e.preventDefault(); tambah(); } };
    box.querySelector(".pp-cari").oninput = (e) => { if (/—\s*\S+@\S+$/.test(e.target.value)) tambah(); };
    (awal || []).forEach((t) => {
      if (t.jenis === "dosen" || t.jenis === "tendik") box.querySelector(`[data-pp=${t.jenis}]`).checked = true;
      else if (t.jenis === "lab") { const c = [...box.querySelectorAll("[data-pp=lab]")].find((i) => i.value === t.nilai); if (c) c.checked = true; }
      else if (t.jenis === "orang") dipilih.set(t.nilai, peta.get(t.nilai) || { email: t.nilai, nama: t.label || t.nilai });
    });
    gambar();
    box._baca = () => [
      ...["dosen", "tendik"].filter((j) => box.querySelector(`[data-pp=${j}]`).checked).map((j) => ({ jenis: j })),
      ...[...box.querySelectorAll("[data-pp=lab]:checked")].map((i) => ({ jenis: "lab", nilai: i.value })),
      ...[...dipilih.keys()].map((e) => ({ jenis: "orang", nilai: e })),
    ];
  }
  const bacaPemilih = (id) => { const b = document.getElementById(id); return b && b._baca ? b._baca() : []; };
  const teksPeserta = (daftar) => (daftar || []).map((t) => t.label).join(" · ");

  /** Pilihan lingkup (satu / seri / grup) untuk ubah, hapus & peserta. */
  function htmlLingkup(nama, r, kataKerja) {
    const seri = r.seri && r.seri.berikutnya > 1, grup = r.grup && r.grup.berikutnya > 1;
    if (!seri && !grup) return "";
    return `<div class="lingkup">${kataKerja ? `<strong>${esc(kataKerja)}</strong>` : ""}
      <label class="cek"><input type="radio" name="${nama}" value="satu" checked> Hanya agenda ${esc(tglPendek(dariIso(r.tanggal)))} di ${esc(r.ruang)}</label>
      ${seri ? `<label class="cek"><input type="radio" name="${nama}" value="seri"> Agenda ini & ${r.seri.berikutnya - 1} berikutnya dalam seri (${esc(r.ruang)} saja)</label>` : ""}
      ${grup ? `<label class="cek"><input type="radio" name="${nama}" value="grup"> Semua ruang ${esc(r.grup.ruang_teks)}${r.grup.tanggal_berikutnya > 1 ? `, tanggal ini & ${r.grup.tanggal_berikutnya - 1} hari berikutnya` : ""} (${r.grup.berikutnya} agenda)</label>` : ""}</div>`;
  }
  async function aturPeserta(r) {
    const res = await Swal.fire({
      title: "Peserta / Undangan", width: 560, showCancelButton: true, confirmButtonText: "Simpan peserta", cancelButtonText: "Batal", confirmButtonColor: "#1b5fd1",
      html: `<div style="text-align:left"><p class="form-hint" style="margin:0 0 10px">Agenda akan muncul di <strong>Pengingat portal MyDTGD</strong> orang yang di-tag,
          walaupun bukan mereka yang memesan. Tidak mengirim email kecuali dicentang di bawah.</p>
        ${htmlPemilih("ppDetail")}
        ${htmlLingkup("lingkupTag", r)}
        <label class="cek" style="margin-top:12px"><input type="checkbox" id="tagEmail"> Kirim email undangan ke peserta yang baru ditambahkan</label></div>`,
      didOpen: () => pasangPemilih("ppDetail", r.peserta),
      preConfirm: () => ({ tag: bacaPemilih("ppDetail"), lingkup: ($("input[name=lingkupTag]:checked") || {}).value || "satu", email: $("#tagEmail").checked }),
    });
    if (!res.isConfirmed) return bukaDetail(r);
    Swal.fire({ title: "Menyimpan…", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
    try {
      const h = await rpc("atur_peserta", { p_id: r.id, p_peserta: res.value.tag, p_lingkup: res.value.lingkup, p_kirim_email: res.value.email });
      if (h.email) pingGas();
      await segarkan(true);
      await Swal.fire({ icon: "success", title: "Peserta tersimpan", timer: 1600, showConfirmButton: false,
        text: `${h.jumlah_agenda > 1 ? h.jumlah_agenda + " agenda" : "Agenda"} diperbarui${h.email ? ` · email undangan ke ${h.email} orang segera dikirim` : ""}.` });
      bukaDetail(r);
    } catch (e) { await swalErr("Gagal menyimpan peserta", e); bukaDetail(r); }
  }

  async function bukaDetail(x) {
    let r;
    Swal.fire({ title: "Memuat…", didOpen: () => Swal.showLoading(), showConfirmButton: false, allowOutsideClick: false });
    try { r = await rpc("rincian", { p_id: x.id }); }
    catch (e) { await swalErr("Gagal memuat detail", e); return segarkan(true); }
    const ubah = bolehUbah(r);
    const dariJadwal = !!(r.dibuat && r.dibuat.sumber === "jadwal");
    const jumlah = r.jumlah_peserta !== undefined ? r.jumlah_peserta : typeof x.peserta === "number" ? x.peserta : null;   // r.peserta = daftar undangan
    const d = dariIso(r.tanggal);
    const ccTeks = r.cc_label || (r.cc_nama && r.cc_nama.length ? r.cc_nama.map((c) => c.nama || c.email).join(", ") : "-");
    const hk = r.seri && r.seri.mode === "periodik" && (r.seri.hari_ulang || []).length === 5;
    const seri = r.seri ? `${r.seri.mode === "berulang" ? "Berulang setiap " + r.seri.hari_ulang.map((h) => HARI[h]).join(", ") : hk ? "Periodik hari kerja (Senin–Jumat)" : "Periodik setiap hari"} · ${tglPendek(dariIso(r.seri.tanggal_awal))} – ${tglPendek(dariIso(r.seri.tanggal_akhir))} (${r.seri.jumlah} agenda)` : null;
    const [jm, mm] = r.mulai.split(":"), [js, ms] = r.selesai.split(":");
    const res = await Swal.fire({
      html: `<div style="text-align:left">
        <div class="det-kepala"><div class="judul">Detil Informasi Penggunaan Ruang</div>
          ${ubah ? `<div class="det-aksi"><button id="editBtn" class="btn-icon-detail" type="button" title="Ubah" aria-label="Ubah agenda">
            <svg width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><path d="M11 4H4a2 2 0 00-2 2v14a2 2 0 002 2h14a2 2 0 002-2v-7M18.5 2.5a2.121 2.121 0 113 3L12 15l-4 1 1-4 9.5-9.5z"></path></svg></button>
            <button id="deleteBtn" class="btn-icon-detail btn-danger-detail" type="button" title="Hapus" aria-label="Hapus agenda">
            <svg width="15" height="15" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><path d="M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16"></path></svg></button></div>` : ""}
        </div>
        ${r.bentrok_lama ? `<div class="info-kecil warn">Agenda ini bentrok dengan agenda lain sejak di sistem lama. Ubah jam/ruang untuk merapikannya.</div>` : ""}
        ${dariJadwal ? `<div class="info-kecil">Terbit dari Simulasi Jadwal. Perubahan di sini tidak mengubah simulasinya, dan dibiarkan saat jadwal diterbitkan ulang.</div>` : ""}
        <div class="form-group"><label for="detTgl">Tanggal Penggunaan</label><input type="text" id="detTgl" value="${esc(tglPanjang(d))}" readonly></div>
        <div class="form-group"><label for="detRuang">Ruangan</label><select id="detRuang" disabled></select></div>
        <div class="form-group"><span class="form-label">Waktu Kegiatan</span><div class="waktu-row">
          <select id="detJamMulai" disabled></select><span>:</span><select id="detMenitMulai" disabled></select><span style="padding:0 4px">s/d</span>
          <select id="detJamSelesai" disabled></select><span>:</span><select id="detMenitSelesai" disabled></select></div></div>
        <div class="form-group"><label for="detAcara">Peruntukan Acara</label><textarea id="detAcara" rows="2" maxlength="500" readonly>${esc(r.acara)}</textarea></div>
        <div class="form-group"><label for="detPeserta">Jumlah Partisipan</label><input type="number" id="detPeserta" value="${jumlah != null ? esc(jumlah) : ""}" readonly></div>
        <div class="form-group"><label for="detPIC">PIC Kegiatan</label><input type="text" id="detPIC" maxlength="150" value="${esc(r.pic)}" readonly></div>
        ${r.peran === "undangan" ? `<div class="info-kecil" style="background:var(--gold-100);color:#7a5b00">★ Anda diundang / terlibat dalam agenda ini — agenda ini muncul di Pengingat portal Anda.</div>` : ""}
        ${(r.peserta && r.peserta.length) || ubah ? `<div class="det-info"><div class="lbl" style="display:flex;justify-content:space-between;align-items:center;gap:8px">Peserta / undangan
            ${ubah ? `<button type="button" class="btn-mini" id="btnAturPeserta">${r.peserta && r.peserta.length ? "Ubah" : "+ Tambah"}</button>` : ""}</div>
          <div class="isi">${r.peserta && r.peserta.length ? esc(teksPeserta(r.peserta)) : '<span style="color:#64748b;font-weight:500">Belum ada — tag peserta agar agenda muncul di Pengingat portal mereka.</span>'}</div></div>` : ""}
        ${r.grup ? `<div class="det-info"><div class="lbl">Dipesan bersama (${r.grup.ruang.length} ruang)</div><div class="isi">${esc(r.grup.ruang.join(", "))}</div></div>` : ""}
        ${seri ? `<div class="det-info"><div class="lbl">Seri pemesanan</div><div class="isi">${esc(seri)}</div></div>` : ""}
        ${r.pemilik ? `<div class="det-info"><div class="lbl">Dipesan oleh</div><div class="isi">${dariJadwal && !r.pemilik.email ? `Simulasi Jadwal${r.dibuat.oleh ? ` (diterbitkan ${esc(r.dibuat.oleh)})` : ""}` : esc(r.pemilik.nama || r.pemilik.email || "-")}${r.pemilik.nama ? ` <span style="color:#64748b;font-weight:500">(${esc(r.pemilik.email)})</span>` : ""}</div></div>
          <div class="det-info"><div class="lbl">CC notifikasi pesanan ke</div><div class="isi">${esc(ccTeks)}</div></div>` : ""}
        <div id="saveContainer" hidden style="margin-top:14px">
          ${isAdmin() ? `<div class="form-group"><label for="detPemilik">Pemilik pesanan <span class="badge gold">Admin</span></label><select id="detPemilik"></select></div>` : ""}
          ${htmlLingkup("lingkupUbah", r, "Terapkan perubahan ke:")}
          <div class="info-kecil" id="infoLingkupUbah" hidden>Tanggal tetap. Pada pilihan "semua ruang", ruangan tiap agenda tidak berubah — yang diubah jam, acara, PIC, dan partisipan.</div>
          <label class="cek" style="margin:12px 0"><input type="checkbox" id="detKirimEmail" ${(r.cc && r.cc.length) || !r.saya ? "checked" : ""}> Kirim email perubahan ke pemesan & CC</label>
          <button id="saveUpdateBtn" class="btn-submit hijau" type="button">Simpan Perubahan Agenda</button>
        </div></div>`,
      showConfirmButton: false, showCloseButton: true, customClass: { popup: "swal-professional-popup" },
      didOpen: () => {
        opsiRuang($("#detRuang"), r.ruang, true);
        opsiJam($("#detJamMulai"), jm); opsiMenit($("#detMenitMulai"), mm);
        opsiJam($("#detJamSelesai"), js); opsiMenit($("#detMenitSelesai"), ms);
        if (!ubah) return;
        $("#editBtn").onclick = async () => {
          const aktif = $("#saveContainer").hidden;
          if (!aktif) { Swal.close(); return bukaDetail(x); }
          $("#saveContainer").hidden = false;
          const tgl = $("#detTgl"); tgl.type = "date"; tgl.value = r.tanggal; tgl.readOnly = false;
          ["detRuang", "detJamMulai", "detMenitMulai", "detJamSelesai", "detMenitSelesai"].forEach((id) => ($("#" + id).disabled = false));
          ["detAcara", "detPeserta", "detPIC"].forEach((id) => ($("#" + id).readOnly = false));
          $$("input[name=lingkupUbah]").forEach((i) => (i.onchange = () => {
            const v = ($("input[name=lingkupUbah]:checked") || {}).value || "satu";
            tgl.disabled = v !== "satu";
            $("#detRuang").disabled = v === "grup";
            if (v === "grup") $("#detRuang").value = r.ruang;
            $("#infoLingkupUbah").hidden = v === "satu";
          }));
          if (isAdmin()) {
            const k = await kontak(), pem = (r.pemilik && r.pemilik.email) || "";
            $("#detPemilik").innerHTML = (k.some((c) => c.email === pem) ? "" : `<option value="${esc(pem)}">${esc(pem || "-")}</option>`) +
              k.map((c) => `<option value="${esc(c.email)}"${c.email === pem ? " selected" : ""}>${esc(c.nama)} (${esc(c.jenis)})</option>`).join("");
          }
          $("#detAcara").focus();
        };
        $("#saveUpdateBtn").onclick = () => simpanUbah(r);
        if ($("#btnAturPeserta")) $("#btnAturPeserta").onclick = () => aturPeserta(r);
        $("#deleteBtn").onclick = () => hapusAgenda(r);
      },
    });
    return res;
  }

  async function simpanUbah(r) {
    const lingkup = ($("input[name=lingkupUbah]:checked") || {}).value || "satu";
    const mulai = `${$("#detJamMulai").value}:${$("#detMenitMulai").value}`, selesai = `${$("#detJamSelesai").value}:${$("#detMenitSelesai").value}`;
    if (menit(selesai) <= menit(mulai)) return Swal.showValidationMessage("Waktu selesai harus setelah waktu mulai!");
    if (!$("#detAcara").value.trim() || !$("#detPIC").value.trim()) return Swal.showValidationMessage("Acara dan PIC wajib diisi.");
    const p = { ruang: $("#detRuang").value, mulai, selesai, acara: $("#detAcara").value, pic: $("#detPIC").value, peserta: $("#detPeserta").value,
                kirim_email: $("#detKirimEmail").checked };
    if (lingkup === "satu") p.tanggal = $("#detTgl").value;
    if (isAdmin() && $("#detPemilik")) p.pemilik_email = $("#detPemilik").value;
    const ok = await Swal.fire({ title: "Konfirmasi Perubahan",
      text: lingkup === "seri" ? `Perbarui ${r.seri.berikutnya} agenda dalam seri ini?` : lingkup === "grup" ? `Perbarui ${r.grup.berikutnya} agenda di ${r.grup.ruang_teks}?` : "Perbarui detail agenda ini?",
      icon: "question", showCancelButton: true, confirmButtonColor: "#15803d", confirmButtonText: "Ya, perbarui", cancelButtonText: "Batal" });
    if (!ok.isConfirmed) return bukaDetail(r);
    Swal.fire({ title: "Menyimpan…", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
    try {
      const h = await rpc("ubah", { p_id: r.id, p: p, p_versi: r.versi, p_lingkup: lingkup });
      if (!h.ok) { await tampilBentrok(h); return bukaDetail(r); }
      if (p.kirim_email) pingGas();
      await segarkan(true);
      Swal.fire({ icon: "success", title: "Berhasil!", text: h.jumlah > 1 ? `${h.jumlah} agenda diperbarui.` : "Agenda telah diperbarui.", timer: 1800, showConfirmButton: false });
    } catch (e) { await swalErr("Gagal memperbarui", e); segarkan(true); }
  }

  async function hapusAgenda(r) {
    const res = await Swal.fire({
      title: "Hapus Agenda?", icon: "warning", showCancelButton: true, confirmButtonColor: "#c53030", confirmButtonText: "Ya, hapus", cancelButtonText: "Batal",
      html: `<div style="text-align:left">Tindakan ini tidak dapat dibatalkan.
        ${htmlLingkup("lingkupHapus", r)}
        <label class="cek" style="margin-top:12px"><input type="checkbox" id="hapusEmail" ${(r.cc && r.cc.length) || !r.saya ? "checked" : ""}> Kirim email pembatalan ke pemesan & CC</label></div>`,
      preConfirm: () => ({ lingkup: ($("input[name=lingkupHapus]:checked") || {}).value || "satu", email: $("#hapusEmail").checked }),
    });
    if (!res.isConfirmed) return bukaDetail(r);
    Swal.fire({ title: "Menghapus…", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
    try {
      const h = await rpc("hapus", { p_id: r.id, p_lingkup: res.value.lingkup, p_kirim_email: res.value.email });
      if (res.value.email) pingGas();
      await segarkan(true);
      Swal.fire({ icon: "success", title: "Terhapus!", text: h.jumlah > 1 ? `${h.jumlah} agenda dihapus.` : "Agenda telah dihapus.", timer: 1800, showConfirmButton: false });
    } catch (e) { await swalErr("Gagal menghapus", e); segarkan(true); }
  }

  /* ---------------------------------------------------------------- formulir pesan */
  let modeForm = "harian";
  function gantiModeForm(m) {
    modeForm = m;
    $$(".booking-tabs .btn-tab").forEach((b) => b.classList.toggle("active", b.dataset.mode === m));
    $("#group-tanggal-tunggal").hidden = m !== "harian";
    $("#group-tanggal-range").hidden = m === "harian";
    $("#group-hari-berulang").hidden = m !== "berulang";
    $("#group-periodik").hidden = m === "harian";
    $("#labelHariKerja").hidden = m !== "periodik";
    $("#infoMode").textContent = { harian: "Satu kali pemakaian pada satu tanggal.",
      berulang: "Pemakaian rutin pada hari-hari tertentu setiap minggu dalam rentang tanggal (mis. kuliah).",
      periodik: "Pemakaian berturut-turut dalam rentang tanggal (mis. UAS, pelatihan). Sabtu/Minggu & hari libur dapat dilewati." }[m];
    pratinjauTanggal();
  }

  /* Daftar tanggal yang akan dipesan (sama dengan aturan database) + tanggal yang dilewati */
  function hitungTanggal() {
    const a = $("#tglAwal").value, b = $("#tglAkhir").value;
    if (modeForm === "harian" || !a || !b || b < a) return null;
    const hari = $$("input[name=repeatDay]:checked").map((c) => Number(c.value));
    const kerja = modeForm === "periodik" && $("#hariKerja").checked, libur = $("#lewatiLibur").checked;
    const pesan = [], lewat = [];
    for (let d = dariIso(a), n = 0; iso(d) <= b && n < 800; d = tambahHari(d, 1), n++) {
      if (modeForm === "berulang" && !hari.includes(d.getDay())) continue;
      const t = iso(d), x = libur && st.libur ? st.libur[t] : null;
      const nl = x && x.holiday === true ? (Array.isArray(x.summary) ? x.summary[0] : x.summary) || "Hari libur" : null; // "perayaan" (holiday:false) tidak dilewati
      if (kerja && (d.getDay() === 0 || d.getDay() === 6)) lewat.push({ t, alasan: HARI[d.getDay()] });
      else if (nl) lewat.push({ t, alasan: nl, libur: true });
      else pesan.push(t);
    }
    return { pesan, lewat };
  }
  function pratinjauTanggal() {
    const el = $("#infoTanggal"), h = hitungTanggal();
    if (!h) { el.hidden = true; return; }
    const tg = (t) => { const d = dariIso(t); return `${HARI[d.getDay()].slice(0, 3)} ${d.getDate()}/${d.getMonth() + 1}`; };
    const libur = h.lewat.filter((x) => x.libur);
    el.hidden = false;
    el.classList.toggle("warn", !h.pesan.length);
    el.innerHTML = h.pesan.length
      ? `<strong>${h.pesan.length} hari dipesan</strong>${h.pesan.length <= 12 ? `: ${esc(h.pesan.map(tg).join(", "))}` : ""}` +
        (h.lewat.length ? `<br>Dilewati ${h.lewat.length} hari${libur.length ? ` — libur: ${esc(libur.map((x) => `${tg(x.t)} (${x.alasan})`).join("; "))}` : ""}` : "")
      : "Tidak ada tanggal yang dipesan pada rentang ini (semua akhir pekan/libur).";
  }

  /* Pilih beberapa ruang sekaligus */
  function bukaMultiRuang(buka) {
    $("#toggleMultiRuang").setAttribute("aria-expanded", String(buka));
    $("#multiRuangContainer").hidden = !buka;
    $("#pilihRuang").disabled = buka;
    if (buka) {
      const awal = $("#pilihRuang").value;
      const grup = { kuliah: "Ruang Kuliah", sidang: "Ruang Sidang/ Rapat", lab: "Ruang Lab", lainnya: "Lainnya" };
      $("#mrDaftar").innerHTML = Object.entries(grup).map(([k, t]) => {
        const r = st.ref.ruang.filter((x) => (x.kelompok || "lainnya") === k);
        if (!r.length) return "";
        return `<div class="mr-grup"><button type="button" class="mr-judul" data-g="${k}" title="Pilih/lepas semua ${esc(t)}">${esc(t)} <span>pilih semua</span></button>
          <div class="mr-isi">${r.map((x) => `<label class="cek mr-cek"><input type="checkbox" class="mr-cb" value="${esc(x.kode)}" data-g="${k}"${x.kode === awal ? " checked" : ""}>
            <span>${esc(x.nama)}<small>${esc(x.kapasitas == null ? "fleksibel" : x.kapasitas + " org")}</small></span></label>`).join("")}</div></div>`;
      }).join("");
      $$(".mr-cb").forEach((c) => (c.onchange = ringkasMulti));
      $$(".mr-judul").forEach((b) => (b.onclick = () => {
        const cb = $$(`.mr-cb[data-g="${b.dataset.g}"]`), semua = cb.every((c) => c.checked);
        cb.forEach((c) => (c.checked = !semua)); ringkasMulti();
      }));
    }
    ringkasMulti();
  }
  function ruangDipilih() {
    if ($("#toggleMultiRuang").getAttribute("aria-expanded") === "true") return $$(".mr-cb:checked").map((c) => c.value);
    return $("#pilihRuang").value ? [$("#pilihRuang").value] : [];
  }
  function ringkasMulti() {
    const r = $$(".mr-cb:checked").map((c) => c.value);
    $("#mrRingkas").innerHTML = r.length ? `<strong>${r.length} ruang dipilih:</strong> ${esc(ringkasRuang(r))}` : "Belum ada ruang dipilih";
  }
  function aturJamSelesai() {
    const a = $("#jamMulai").value, s = $("#jamSelesai"), lama = s.value;
    opsiJam(s, lama && lama >= a ? lama : a);
    [...s.options].forEach((o) => { if (o.value < a) o.remove(); });
  }
  async function bukaForm() {
    if (!st.sesi) {
      const r = await Swal.fire({ icon: "info", title: "Masuk untuk memesan", text: "Pemesanan ruang memerlukan login MyDTGD (akun SSO UGM dosen/tendik).",
        showCancelButton: true, confirmButtonText: "Masuk lewat portal", cancelButtonText: "Nanti", confirmButtonColor: "#1b5fd1" });
      if (r.isConfirmed) location.href = MyDTGD.urlPortal("./pesanruang/");
      return;
    }
    if (!bolehPesan()) return Swal.fire({ icon: "warning", title: "Akses terbatas", text: "Akun Anda tidak memiliki akses memesan ruang. Pemesanan khusus dosen & tendik." });
    const f = $("#bookingForm");
    f.reset(); gantiModeForm("harian");
    const t = iso(st.selected);
    $("#tglKegiatan").value = t; $("#tglAwal").value = t; $("#tglAkhir").value = "";
    opsiRuang($("#pilihRuang"), "");
    bukaMultiRuang(false);
    $("#hariKerja").checked = true; $("#lewatiLibur").checked = true; pratinjauTanggal();
    opsiJam($("#jamMulai"), "08"); opsiMenit($("#menitMulai"), "00");
    opsiJam($("#jamSelesai"), "09"); opsiMenit($("#menitSelesai"), "00");
    $("#picKegiatan").value = (st.me && st.me.nama) || "";
    $("#kirimEmail").checked = true;
    $("#toggleCC").setAttribute("aria-expanded", "false"); $("#dropdownCCContainer").hidden = true;
    $("#modeCC").value = "individu"; aturModeCC();
    $("#selectLab").innerHTML = (st.ref.lab || []).map((l) => `<option value="${esc(l)}">${esc(l)}</option>`).join("");
    $("#togglePeserta").setAttribute("aria-expanded", "false"); $("#pesertaContainer").hidden = true;
    $("#pesertaContainer").innerHTML = htmlPemilih("ppForm") + `<label class="cek" style="margin-top:10px"><input type="checkbox" id="undangEmail"> Kirim email undangan ke peserta</label>`;
    bukaModal($("#bookingModal"));
    $("#tglKegiatan").focus();
    const k = await kontak();
    const opsi = `<option value="">-- Tanpa CC --</option>` + k.map((c) => `<option value="${esc(c.email)}">${esc(c.nama)} (${esc(c.jenis)})</option>`).join("");
    $$(".cc-pilih").forEach((s) => (s.innerHTML = opsi));
    pasangPemilih("ppForm", []);
    if (isAdmin()) $("#pilihPemilik").innerHTML = `<option value="">— Saya sendiri —</option>` + k.map((c) => `<option value="${esc(c.email)}">${esc(c.nama)} (${esc(c.jenis)})</option>`).join("");
  }
  function aturModeCC() {
    const m = $("#modeCC").value;
    $("#individuCCContainer").hidden = m !== "individu";
    $("#groupLabContainer").hidden = m !== "lab";
  }
  async function kirimForm(e) {
    e.preventDefault();
    if (st.sibuk) return;
    const p = {
      mode: modeForm, ruang_list: ruangDipilih(), acara: $("#namaAcara").value.trim(), pic: $("#picKegiatan").value.trim(),
      peserta: $("#jumlahPartisipan").value, mulai: `${$("#jamMulai").value}:${$("#menitMulai").value}`, selesai: `${$("#jamSelesai").value}:${$("#menitSelesai").value}`,
      kirim_email: $("#kirimEmail").checked, cc_mode: "individu", cc_individu: [], cc_manual: "",
    };
    if (modeForm === "harian") p.tanggal = $("#tglKegiatan").value;
    else { p.tanggal_awal = $("#tglAwal").value; p.tanggal_akhir = $("#tglAkhir").value; }
    if (modeForm === "berulang") p.hari_ulang = $$("input[name=repeatDay]:checked").map((c) => Number(c.value));
    const rencana = hitungTanggal();
    if (modeForm !== "harian") {
      p.hari_kerja = modeForm === "periodik" && $("#hariKerja").checked;
      p.lewati_tanggal = rencana ? rencana.lewat.filter((x) => x.libur).map((x) => x.t) : [];
    }
    const ccTerbuka = $("#toggleCC").getAttribute("aria-expanded") === "true";
    if (ccTerbuka) {
      p.cc_mode = $("#modeCC").value; p.cc_lab = $("#selectLab").value; p.cc_manual = $("#ccManual").value;
      p.cc_individu = $$(".cc-pilih").map((s) => s.value).filter(Boolean);
    }
    if (isAdmin() && $("#pilihPemilik").value) p.pemilik_email = $("#pilihPemilik").value;
    // pemeriksaan ringan di browser (aturan lengkap diperiksa database)
    const salah = (m) => Swal.fire({ icon: "error", title: "Periksa isian", text: m, confirmButtonColor: "#1b5fd1" });
    if (modeForm === "harian" && !p.tanggal) return salah("Tanggal wajib diisi.");
    if (modeForm !== "harian" && (!p.tanggal_awal || !p.tanggal_akhir)) return salah("Tanggal awal dan akhir wajib diisi.");
    if (modeForm === "berulang" && !p.hari_ulang.length) return salah("Pilih minimal satu hari perulangan.");
    if (!p.ruang_list.length) return salah("Pilih ruangan.");
    if (rencana && !rencana.pesan.length) return salah("Tidak ada tanggal yang dipesan pada rentang ini (semua akhir pekan/libur).");
    if (!p.acara) return salah("Nama acara wajib diisi.");
    if (!p.pic) return salah("PIC kegiatan wajib diisi.");
    if (menit(p.selesai) <= menit(p.mulai)) return salah("Waktu selesai harus setelah waktu mulai!");
    if (ccTerbuka && p.cc_mode === "seluruh") {
      const n = (st.kontak || []).filter((c) => c.jenis === "Dosen").length;
      const k = await Swal.fire({ title: "Konfirmasi Pengiriman Massal", text: `Notifikasi akan dikirim kepada SELURUH DOSEN (${n} orang). Lanjutkan?`,
        icon: "warning", showCancelButton: true, confirmButtonText: "Ya, kirim ke seluruh dosen", cancelButtonText: "Batal", confirmButtonColor: "#1b5fd1" });
      if (!k.isConfirmed) return;
    }
    const ruangNama = p.ruang_list.length > 1 ? `${p.ruang_list.length} ruang (${ringkasRuang(p.ruang_list)})`
      : (st.ref.ruang.find((r) => r.kode === p.ruang_list[0]) || {}).nama || p.ruang_list[0];
    const nHari = rencana ? rencana.pesan.length : 1;
    const k = await Swal.fire({ title: "Kirim Pesanan?", icon: "question", showCancelButton: true,
      text: `Memesan ${ruangNama} untuk ${p.acara}${nHari > 1 ? ` selama ${nHari} hari` : ""}${p.ruang_list.length > 1 && nHari > 1 ? ` (${p.ruang_list.length * nHari} agenda)` : ""}.`,
      confirmButtonText: "Ya, kirim", cancelButtonText: "Batal", confirmButtonColor: "#15803d" });
    if (!k.isConfirmed) return;
    st.sibuk = true; $("#btnKirim").disabled = true;
    Swal.fire({ title: "Menyimpan…", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
    try {
      const h = await rpc("pesan", { p });
      if (!h.ok) { await tampilBentrok(h); return; }
      const tag = $("#togglePeserta").getAttribute("aria-expanded") === "true" ? bacaPemilih("ppForm") : [];
      let galatTag = null, emailTag = 0;
      if (tag.length) {
        try { emailTag = (await rpc("atur_peserta", { p_id: h.ids[0], p_peserta: tag, p_lingkup: h.grup_id ? "grup" : "seri", p_kirim_email: $("#undangEmail").checked })).email; }
        catch (err) { galatTag = pesanError(err); }
      }
      if (p.kirim_email || emailTag) pingGas();
      tutupModal($("#bookingModal"));
      const d = dariIso(p.tanggal || p.tanggal_awal);
      st.selected = d; st.viewDate = new Date(d.getFullYear(), d.getMonth(), 1);
      await segarkan(true);
      if (galatTag) Swal.fire({ icon: "warning", title: "Pesanan tersimpan, peserta belum", text: `Peserta gagal disimpan: ${galatTag} Atur ulang lewat detail agenda.` });
      else Swal.fire({ icon: "success", title: "Berhasil!", confirmButtonColor: "#15803d",
        text: `${h.jumlah > 1 ? `${h.jumlah} agenda tersimpan${h.jumlah_ruang > 1 ? ` (${h.jumlah_ruang} ruang × ${h.jumlah_tanggal} hari)` : ""}.` : "Pesanan tersimpan."}${(h.dilewati || []).length ? ` ${h.dilewati.length} tanggal libur/akhir pekan dilewati.` : ""}${tag.length ? " Peserta ditandai — agenda muncul di Pengingat portal mereka." : ""}${p.kirim_email ? " Email konfirmasi segera dikirim." : ""}` });
    } catch (err) {
      swalErr("Gagal menyimpan", err);
    } finally { st.sibuk = false; $("#btnKirim").disabled = false; }
  }

  /* ---------------------------------------------------------------- filter ruang */
  async function filterRuang() {
    const grup = { sidang: "Ruang Sidang/ Rapat", kuliah: "Ruang Kuliah", lab: "Ruang Lab", lainnya: "Lainnya" };
    const aktif = new Set(ruangAktif().map((r) => r.kode));
    const { value } = await Swal.fire({
      title: "Filter Ruangan", width: 520,
      html: `<div style="display:flex;justify-content:space-between;margin-bottom:12px;border-bottom:1px solid #eee;padding-bottom:10px">
          <button type="button" class="btn-mini" id="fltSemua">Pilih Semua</button><button type="button" class="btn-mini" id="fltHapus">Hapus Semua</button></div>
        <div style="display:flex;flex-wrap:wrap;gap:12px;margin-bottom:12px;padding:10px;background:#f6f8fb;border-radius:10px;justify-content:center">
          ${Object.entries(grup).map(([k, t]) => `<label class="cek"><input type="checkbox" class="grup-cb" data-g="${k}"> ${t}</label>`).join("")}</div>
        <div style="display:grid;grid-template-columns:1fr 1fr;text-align:left;gap:8px;max-height:260px;overflow-y:auto;padding:6px;border:1px solid #edf2f7;border-radius:8px">
          ${st.ref.ruang.map((r) => `<label class="cek"><input type="checkbox" class="room-cb" value="${esc(r.kode)}" data-g="${esc(r.kelompok)}" ${aktif.has(r.kode) ? "checked" : ""}> ${esc(r.nama)}</label>`).join("")}</div>`,
      showCancelButton: true, confirmButtonText: "Terapkan Filter", cancelButtonText: "Batal", confirmButtonColor: "#1b5fd1",
      didOpen: () => {
        const rc = $$(".room-cb"), gc = $$(".grup-cb");
        const sinkron = () => gc.forEach((g) => { const a = rc.filter((r) => r.dataset.g === g.dataset.g); g.checked = a.length > 0 && a.every((r) => r.checked); });
        sinkron();
        $("#fltSemua").onclick = () => { rc.forEach((c) => (c.checked = true)); sinkron(); };
        $("#fltHapus").onclick = () => { rc.forEach((c) => (c.checked = false)); sinkron(); };
        gc.forEach((g) => (g.onchange = () => { rc.filter((r) => r.dataset.g === g.dataset.g).forEach((r) => (r.checked = g.checked)); }));
        rc.forEach((r) => (r.onchange = sinkron));
      },
      preConfirm: () => {
        const v = $$(".room-cb:checked").map((c) => c.value);
        if (!v.length) Swal.showValidationMessage("Pilih minimal satu ruangan!");
        return v;
      },
    });
    if (value) {
      st.filter = value.length === st.ref.ruang.length ? null : value;
      try { st.filter ? localStorage.setItem("pesanruang.filter", JSON.stringify(st.filter)) : localStorage.removeItem("pesanruang.filter"); } catch (_) { /* abaikan */ }
      renderTabel();
    }
  }

  /* ---------------------------------------------------------------- list agenda */
  function rentangList() {
    if (st.listMode === "weekly") { const a = seninDari(st.listAnchor); return [a, tambahHari(a, 6)]; }
    const d = new Date(st.listAnchor.getFullYear(), st.listAnchor.getMonth(), st.listAnchor.getDate());
    return [d, d];
  }
  async function renderList() {
    const [a, b] = rentangList();
    $("#listTitle").textContent = st.listMode === "weekly" ? "List Agenda Mingguan" : "List Agenda Harian";
    $("#listRangeText").textContent = st.listMode === "weekly" ? `${a.getDate()} ${BULAN[a.getMonth()]} — ${b.getDate()} ${BULAN[b.getMonth()]} ${b.getFullYear()}` : tglPanjang(a);
    $("#btnListWeekly").classList.toggle("active", st.listMode === "weekly");
    $("#btnListDaily").classList.toggle("active", st.listMode === "daily");
    try { await Agenda.muat([bulanKey(a), bulanKey(b)]); } catch (e) { toast(pesanError(e), "bad"); }
    const rows = Agenda.rentang(a, b).filter((x) => $("#listBerulang").checked || x.tipe !== "berulang");
    $("#listTableContainer").innerHTML = window.PR.htmlList(rows, { sorot: new Date(), urutan: urutanRuang() });
  }

  /* ---------------------------------------------------------------- kelola (admin) */
  let admData = null, admTab = "ruang";
  async function bukaKelola(tab) {
    if (!isAdmin()) return;
    admTab = tab || admTab;
    bukaModal($("#adminModal"));
    $("#admIsi").innerHTML = `<div class="loader-content" style="display:flex;flex-direction:column;align-items:center;padding:40px"><div class="loader"></div>Memuat…</div>`;
    try { admData = await rpc("admin_data"); } catch (e) { $("#admIsi").innerHTML = `<p class="muted">${esc(pesanError(e))}</p>`; return; }
    renderKelola();
  }
  function renderKelola() {
    $$("#admTabs button").forEach((b) => b.classList.toggle("active", b.dataset.tab === admTab));
    const isi = $("#admIsi");
    if (admTab === "ruang") {
      const kel = ["sidang", "kuliah", "lab", "lainnya"];
      const baris = (r, baru) => `<tr data-kode="${esc(r.kode || "")}">
        <td>${baru ? `<input name="kode" placeholder="Kode baru" maxlength="40">` : `<strong>${esc(r.kode)}</strong>`}</td>
        <td><input name="nama" value="${esc(r.nama || "")}" maxlength="80"></td>
        <td><input name="kapasitas" type="number" min="1" max="5000" value="${r.kapasitas != null ? esc(r.kapasitas) : ""}" placeholder="fleksibel"></td>
        <td><select name="kelompok">${kel.map((k) => `<option${k === (r.kelompok || "sidang") ? " selected" : ""}>${k}</option>`).join("")}</select></td>
        <td><input name="urutan" type="number" min="0" max="999" value="${esc(r.urutan != null ? r.urutan : 50)}" style="width:70px"></td>
        <td style="text-align:center"><input name="cek_bentrok" type="checkbox" ${r.cek_bentrok !== false ? "checked" : ""}></td>
        <td style="text-align:center"><input name="aktif" type="checkbox" ${r.aktif !== false ? "checked" : ""}></td>
        <td style="text-align:center">${baru ? "" : esc(r.jumlah_pesanan)}</td>
        <td><button type="button" class="btn-mini primer" data-simpan>${baru ? "Tambah" : "Simpan"}</button></td></tr>`;
      isi.innerHTML = `<p class="muted kecil" style="margin-top:0">Kapasitas kosong = area fleksibel (tanpa batas). "Cek bentrok" mati = boleh dipakai bersamaan (mis. Lainnya).
        Ruang yang sudah punya agenda tidak dihapus, cukup dinonaktifkan. Urutan = urutan kolom di tabel.</p>
        <div style="overflow-x:auto"><table class="adm-tabel"><thead><tr><th>Kode</th><th>Nama tampil</th><th>Kapasitas</th><th>Kelompok</th><th>Urutan</th><th>Cek bentrok</th><th>Aktif</th><th>Agenda</th><th></th></tr></thead>
        <tbody>${admData.ruang.map((r) => baris(r, false)).join("")}${baris({}, true)}</tbody></table></div>`;
      $$("[data-simpan]", isi).forEach((b) => (b.onclick = async () => {
        const tr = b.closest("tr"), v = (n) => tr.querySelector(`[name=${n}]`);
        const p = { kode: tr.dataset.kode || v("kode").value.trim(), nama: v("nama").value.trim(), kapasitas: v("kapasitas").value, kelompok: v("kelompok").value,
                    urutan: v("urutan").value, cek_bentrok: v("cek_bentrok").checked, aktif: v("aktif").checked };
        if (!p.kode) return toast("Kode ruang wajib diisi.", "bad");
        b.disabled = true;
        try { await rpc("simpan_ruang", { p }); toast(`Ruang ${p.kode} tersimpan.`, "ok"); await muatReferensi(); bukaKelola("ruang"); renderTabel(); }
        catch (e) { toast(pesanError(e), "bad"); b.disabled = false; }
      }));
    } else if (admTab === "pengaturan") {
      const g = admData.pengaturan, f = (n, l, t = "text", h = "", x = "") => `<div class="form-group"><label for="pg_${n}">${l}</label>
        <input id="pg_${n}" name="${n}" type="${t}" value="${esc(g[n] == null ? "" : String(g[n]).slice(0, t === "time" ? 5 : 500))}" ${x}>${h ? `<small class="form-hint">${h}</small>` : ""}</div>`;
      isi.innerHTML = `<form id="formPengaturan"><div class="adm-grid">
        ${f("jam_buka", "Jam buka", "time")}${f("jam_tutup", "Jam tutup", "time", "Agenda harus selesai paling lambat jam ini.")}
        ${f("durasi_panjang_jam", "Durasi \"lama\" (jam)", "number", "Kegiatan sepanjang ini atau lebih wajib dipesan paling lambat H-…", 'step="0.5" min="1" max="24"')}
        ${f("min_hari_durasi_panjang", "H- minimal untuk durasi lama", "number", "", 'min="0" max="60"')}
        ${f("maks_cc_individu", "Maks. CC perorangan", "number", "", 'min="0" max="20"')}
        ${f("maks_hari_seri", "Maks. rentang seri (hari)", "number", "Berulang/periodik.", 'min="1" max="731"')}
        ${f("kontak_admin", "Kontak admin (tampil di panduan & pesan galat)")}
        ${f("nama_pengirim", "Nama pengirim email")}
        ${f("balas_ke", "Balas-ke (reply-to) email", "email", "Kosongkan bila tidak perlu.")}
        ${f("url_publik", "URL halaman Pesan Ruang", "url", "Dicantumkan di email.")}
        </div>${f("gas_url", "URL web app GAS notifikasi", "url", "https://script.google.com/macros/s/…/exec — dipanggil setelah memesan agar email langsung terkirim.")}
        <button type="submit" class="btn-submit" style="max-width:260px">Simpan Pengaturan</button>
        <p class="muted kecil">Terakhir diubah: ${esc(g.diubah_oleh || "-")} · ${esc(new Date(g.updated_at).toLocaleString("id-ID"))}</p></form>`;
      $("#formPengaturan").onsubmit = async (e) => {
        e.preventDefault();
        const p = Object.fromEntries($$("#formPengaturan input").map((i) => [i.name, i.value]));
        try { await rpc("simpan_pengaturan", { p }); toast("Pengaturan tersimpan.", "ok"); await muatReferensi(); bukaKelola("pengaturan"); }
        catch (err) { toast(pesanError(err), "bad"); }
      };
    } else if (admTab === "notifikasi") {
      const g = admData.gas, n = admData.notifikasi, hit = n.hitung || {};
      const lalu = g.kontak_at ? Math.round((Date.now() - new Date(g.kontak_at)) / 60000) : null;
      const sehat = lalu != null && lalu <= 15;
      const LBL = { antre: ["Antre", "warn"], proses: ["Diproses", ""], terkirim: ["Terkirim", "ok"], gagal: ["Gagal", "bad"], dibatalkan: ["Dibatalkan", "dim"] };
      isi.innerHTML = `<div class="det-info" style="margin-top:0"><div class="lbl">Status GAS pengirim (akun geodesi@ugm.ac.id)</div>
          <div class="isi" style="color:inherit">${g.kontak_at ? `<span class="badge ${sehat ? "ok" : "warn"}">${sehat ? "Aktif" : "Tidak ada kabar"}</span> terakhir ${lalu} menit lalu · sisa kuota email ${esc(g.kuota_sisa)} · ${esc(g.versi || "")}`
            : `<span class="badge warn">Belum terhubung</span> Pasang GAS PesanRuang_Notifikasi.gs (lihat panduan di kepala file).`}
          ${g.galat ? `<br><span style="color:var(--red-600)">Galat terakhir: ${esc(g.galat)}</span>` : ""}
          <br>Token GAS: ${g.token_ada ? `ada (dibuat ${esc(new Date(g.token_dibuat_at).toLocaleString("id-ID"))}${g.token_dibuat_oleh ? " oleh " + esc(g.token_dibuat_oleh) : ""})` : "belum dibuat"}</div>
          <div style="margin-top:10px;display:flex;gap:8px;flex-wrap:wrap">
            <button type="button" class="btn-mini primer" id="btnProses">Proses antrean sekarang</button>
            ${admData.superadmin ? `<button type="button" class="btn-mini" id="btnToken">${g.token_ada ? "Ganti" : "Buat"} token GAS</button>` : ""}
            <button type="button" class="btn-mini" id="btnMuatNotif">Muat ulang</button></div>
          <div id="kotakToken"></div></div>
        <p style="margin:14px 0 8px">${Object.entries(LBL).map(([k, [t, c]]) => `<span class="badge ${c}">${t}: ${hit[k] || 0}</span>`).join(" ")}</p>
        <div style="overflow-x:auto;max-height:380px"><table class="adm-tabel"><thead><tr><th>#</th><th>Jenis</th><th>Agenda</th><th>Kepada</th><th>Status</th><th>Dibuat</th><th></th></tr></thead><tbody>
        ${(n.terbaru || []).map((x) => `<tr><td>${x.id}</td><td>${esc(x.jenis)}</td><td style="text-align:left">${esc(x.acara || "")}<br><span class="muted kecil">${esc(x.ruang || "")} · ${esc(x.tanggal || "")}</span></td>
          <td style="text-align:left">${esc(x.kepada)}${x.jumlah_cc ? ` <span class="muted kecil">+${x.jumlah_cc} CC</span>` : ""}</td>
          <td><span class="badge ${(LBL[x.status] || [])[1] || ""}">${esc((LBL[x.status] || [x.status])[0])}</span>${x.galat ? `<br><span class="kecil" style="color:var(--red-600)">${esc(x.galat)}</span>` : ""}</td>
          <td class="kecil">${esc(new Date(x.created_at).toLocaleString("id-ID"))}</td>
          <td>${x.status === "gagal" || x.status === "dibatalkan" ? `<button class="btn-mini" data-ulang="${x.id}" type="button">Kirim ulang</button>` : ""}
              ${x.status === "antre" || x.status === "gagal" ? `<button class="btn-mini bahaya" data-batal="${x.id}" type="button">Batalkan</button>` : ""}</td></tr>`).join("") || `<tr><td colspan="7" class="muted">Belum ada notifikasi.</td></tr>`}
        </tbody></table></div>`;
      $("#btnProses").onclick = () => { if (!st.ref.pengaturan.gas_url) return toast("URL web app GAS belum diisi di Pengaturan.", "bad"); pingGas(); toast("Permintaan proses dikirim ke GAS. Muat ulang dalam ±1 menit."); };
      $("#btnMuatNotif").onclick = () => bukaKelola("notifikasi");
      if ($("#btnToken")) $("#btnToken").onclick = async () => {
        const k = await Swal.fire({ title: "Buat token GAS baru?", text: "Token lama langsung tidak berlaku; salin token baru ke Script Properties PR_TOKEN di GAS.", icon: "warning",
          showCancelButton: true, confirmButtonText: "Buat token", cancelButtonText: "Batal" });
        if (!k.isConfirmed) return;
        try {
          const tkn = await rpc("buat_token_gas");
          $("#kotakToken").innerHTML = `<p class="kecil" style="margin:10px 0 0"><strong>Salin sekarang</strong> — token hanya ditampilkan sekali:</p><div class="kotak-token">${esc(tkn)}</div>
            <button type="button" class="btn-mini" id="salinToken">Salin</button>`;
          $("#salinToken").onclick = () => navigator.clipboard.writeText(tkn).then(() => toast("Token disalin.", "ok"));
        } catch (e) { toast(pesanError(e), "bad"); }
      };
      $$("[data-ulang]", isi).forEach((b) => (b.onclick = async () => { try { await rpc("kirim_ulang_notifikasi", { p_id: Number(b.dataset.ulang) }); pingGas(); bukaKelola("notifikasi"); } catch (e) { toast(pesanError(e), "bad"); } }));
      $$("[data-batal]", isi).forEach((b) => (b.onclick = async () => { try { await rpc("batalkan_notifikasi", { p_id: Number(b.dataset.batal) }); bukaKelola("notifikasi"); } catch (e) { toast(pesanError(e), "bad"); } }));
    } else if (admTab === "bentrok") {
      const rows = admData.bentrok_lama || [];
      isi.innerHTML = `<p class="muted kecil" style="margin-top:0">Agenda hasil impor yang sudah tumpang-tindih di sistem lama (30 hari terakhir ke depan). Buka lalu ubah jam/ruang atau hapus salah satunya;
        tanda bentrok hilang setelah agenda berhasil diubah tanpa bentrok.</p>
        ${rows.length ? `<table class="adm-tabel"><thead><tr><th>Tanggal</th><th>Waktu</th><th>Ruang</th><th>Acara</th><th></th></tr></thead><tbody>
          ${rows.map((x) => `<tr><td>${esc(tglPendek(dariIso(x.tanggal)))}</td><td>${esc(x.mulai)}–${esc(x.selesai)}</td><td>${esc(x.ruang)}</td><td style="text-align:left">${esc(x.acara)}</td>
            <td><button type="button" class="btn-mini" data-buka="${x.id}">Buka</button></td></tr>`).join("")}</tbody></table>`
          : `<p class="badge ok" style="font-size:.9rem;padding:8px 14px">Tidak ada bentrok data lama.</p>`}`;
      $$("[data-buka]", isi).forEach((b) => (b.onclick = () => {
        const x = rows.find((r) => String(r.id) === b.dataset.buka);
        tutupModal($("#adminModal"));
        pilihTanggal(dariIso(x.tanggal)).then(() => bukaDetail(x));
      }));
    }
  }

  /* ---------------------------------------------------------------- boot */
  async function muatReferensi() {
    st.ref = await rpc("referensi");
    const p = st.ref.pengaturan;
    $("#kontakAdmin").textContent = p.kontak_admin;
    $("#aturanDurasi").textContent = String(p.durasi_panjang_jam).replace(/\.0$/, "");
    $("#aturanHari").textContent = p.min_hari_durasi_panjang;
    if (st.filter) st.filter = st.filter.filter((k) => st.ref.ruang.some((r) => r.kode === k));
    if (st.filter && !st.filter.length) st.filter = null;
  }

  /** Tampilan rapat (semua ruang muat satu layar) = bawaan; tampilan lebar bila dipilih pengguna (diingat). */
  function terapkanLebar() {
    const rapat = st.tampilan === "harian" && !st.lebar;
    $("#agendaTable").classList.toggle("tight-layout", rapat);
    $("#iconTight").hidden = rapat; $("#iconLoose").hidden = !rapat;
    $("#btnToggleLayout").classList.toggle("aktif", !!st.lebar);
    $("#btnToggleLayout").title = rapat ? "Ganti ke tampilan lebar (kolom ruang lebih besar, geser ke samping)" : "Ganti ke tampilan rapat (semua ruang muat satu layar)";
  }

  function pasangKontrol() {
    $("#prevMonth").onclick = async () => { st.viewDate = new Date(st.viewDate.getFullYear(), st.viewDate.getMonth() - 1, 1); await pastikanData(); renderKalender(); };
    $("#nextMonth").onclick = async () => { st.viewDate = new Date(st.viewDate.getFullYear(), st.viewDate.getMonth() + 1, 1); await pastikanData(); renderKalender(); };
    $("#btnPrevDay").onclick = () => pilihTanggal(tambahHari(st.selected, st.tampilan === "mingguan" ? -7 : -1));
    $("#btnNextDay").onclick = () => pilihTanggal(tambahHari(st.selected, st.tampilan === "mingguan" ? 7 : 1));
    $("#btnToday").onclick = () => pilihTanggal(new Date());
    $("#openModal").onclick = bukaForm;
    $("#btnSync").onclick = async () => {
      Swal.fire({ title: "Sinkronisasi Data…", text: "Mengambil jadwal terbaru dari server", allowOutsideClick: false, didOpen: () => Swal.showLoading() });
      try { await muatReferensi(); } catch (e) { toast(pesanError(e), "bad"); }
      Agenda.bulan.clear();
      await segarkan(true);
      Swal.close();
    };
    $("#btnMyBooking").onclick = function () {
      if (!st.sesi) return Swal.fire({ icon: "info", title: "Masuk dulu", text: "Masuk lewat portal MyDTGD untuk menyorot pesanan Anda." });
      st.sorotSaya = !st.sorotSaya;
      this.classList.toggle("aktif", st.sorotSaya); this.setAttribute("aria-pressed", String(st.sorotSaya));
      renderTabel();
    };
    $("#btnFilterRuang").onclick = filterRuang;
    $("#btnKelola").onclick = () => bukaKelola("ruang");
    $$("#admTabs button").forEach((b) => (b.onclick = () => { admTab = b.dataset.tab; renderKelola(); }));
    $("#btnToggleView").onclick = () => {
      st.tampilan = st.tampilan === "harian" ? "mingguan" : "harian";
      $("#textToggleView").textContent = st.tampilan === "harian" ? "View per Minggu" : "View per Hari";
      $("#btnToggleLayout").hidden = st.tampilan === "mingguan";
      terapkanLebar();
      segarkan();
    };
    $("#btnToggleLayout").onclick = () => {
      st.lebar = !st.lebar;
      try { st.lebar ? localStorage.setItem("pesanruang.lebar", "1") : localStorage.removeItem("pesanruang.lebar"); } catch (_) { /* abaikan */ }
      terapkanLebar();
      if (!st.lebar) $("#tableWrapper").scrollLeft = 0;
      tataBlok();
      setTimeout(updateTimeMarker, 100);
    };
    // panduan (terlipat secara bawaan; pilihan diingat)
    $("#panduan").addEventListener("toggle", () => {
      try { $("#panduan").open ? localStorage.setItem("pesanruang.panduan", "1") : localStorage.removeItem("pesanruang.panduan"); } catch (_) { /* abaikan */ }
      requestAnimationFrame(() => { tataBlok(); updateTimeMarker(); });
    });
    // list
    $("#btnListView").onclick = () => { st.listAnchor = new Date(st.selected); bukaModal($("#listModal")); renderList(); };
    $("#btnListWeekly").onclick = () => { st.listMode = "weekly"; renderList(); };
    $("#btnListDaily").onclick = () => { st.listMode = "daily"; renderList(); };
    $("#listBerulang").onchange = renderList;
    $("#listPrev").onclick = () => { st.listAnchor = tambahHari(st.listAnchor, st.listMode === "weekly" ? -7 : -1); renderList(); };
    $("#listNext").onclick = () => { st.listAnchor = tambahHari(st.listAnchor, st.listMode === "weekly" ? 7 : 1); renderList(); };
    $("#btnOpenNewTab").onclick = () => window.open(`list.html?mode=${st.listMode}&date=${iso(st.listAnchor)}${$("#listBerulang").checked ? "&berulang=1" : ""}`, "_blank", "noopener");
    // form
    $$(".booking-tabs .btn-tab").forEach((b) => (b.onclick = () => gantiModeForm(b.dataset.mode)));
    $("#jamMulai").onchange = aturJamSelesai;
    $("#modeCC").onchange = aturModeCC;
    $("#toggleCC").onclick = () => {
      const buka = $("#toggleCC").getAttribute("aria-expanded") !== "true";
      $("#toggleCC").setAttribute("aria-expanded", String(buka)); $("#dropdownCCContainer").hidden = !buka;
    };
    $("#bookingForm").onsubmit = kirimForm;
    $("#toggleMultiRuang").onclick = () => bukaMultiRuang($("#toggleMultiRuang").getAttribute("aria-expanded") !== "true");
    $("#mrHapus").onclick = () => { $$(".mr-cb").forEach((c) => (c.checked = false)); ringkasMulti(); };
    ["tglAwal", "tglAkhir", "hariKerja", "lewatiLibur"].forEach((id) => $("#" + id).addEventListener("change", pratinjauTanggal));
    $$("input[name=repeatDay]").forEach((c) => c.addEventListener("change", pratinjauTanggal));
    $("#togglePeserta").onclick = () => {
      const buka = $("#togglePeserta").getAttribute("aria-expanded") !== "true";
      $("#togglePeserta").setAttribute("aria-expanded", String(buka)); $("#pesertaContainer").hidden = !buka;
    };
    // modal umum
    $$(".modal [data-tutup]").forEach((b) => (b.onclick = () => tutupModal(b.closest(".modal"))));
    $$(".modal").forEach((m) => m.addEventListener("mousedown", (e) => { if (e.target === m) tutupModal(m); }));
    document.addEventListener("keydown", (e) => { if (e.key === "Escape" && !(window.Swal && Swal.isVisible())) $$(".modal.buka").forEach(tutupModal); });
    // pengguna
    const trig = $("#userTrigger"), dd = $("#userDropdown");
    trig.onclick = (e) => { e.stopPropagation(); dd.hidden = !dd.hidden; trig.setAttribute("aria-expanded", String(!dd.hidden)); };
    document.addEventListener("click", (e) => { if (!dd.hidden && !dd.contains(e.target)) { dd.hidden = true; trig.setAttribute("aria-expanded", "false"); } });
    $("#btnLogout").onclick = async () => {
      try { sessionStorage.removeItem("mydtgd.portal.session"); sessionStorage.removeItem("user"); } catch (_) { /* abaikan */ }
      await MyDTGD.keluar();
      location.reload();
    };
    $("#btnLihatPengguna").onclick = () => gantiMode("pengguna");
    $("#btnLihatAdmin").onclick = () => gantiMode(null);
    $("#btnModeKembali").onclick = () => gantiMode(null);
    let antre = 0;
    const tataUlang = () => { cancelAnimationFrame(antre); antre = requestAnimationFrame(() => { tataBlok(); updateTimeMarker(); }); };
    window.addEventListener("resize", tataUlang);
    if (window.ResizeObserver) new ResizeObserver(tataUlang).observe($("#agendaTable"));
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(tataUlang);
  }

  async function boot() {
    $("#yearNow").textContent = String(new Date().getFullYear());
    if (!window.MyDTGD || !MyDTGD.db || !window.Swal) {
      $("#tableBody").innerHTML = `<tr><td style="padding:40px">Modul tidak termuat. Periksa koneksi internet lalu muat ulang halaman.</td></tr>`;
      return;
    }
    try { const f = JSON.parse(localStorage.getItem("pesanruang.filter") || "null"); if (Array.isArray(f)) st.filter = f; } catch (_) { /* abaikan */ }
    try { st.lebar = localStorage.getItem("pesanruang.lebar") === "1"; $("#panduan").open = localStorage.getItem("pesanruang.panduan") === "1"; } catch (_) { st.lebar = false; }
    pasangKontrol();
    terapkanLebar();
    loading(true);
    st.sesi = await MyDTGD.sesi();
    try {
      await muatReferensi();
      if (st.sesi) {
        try { st.me = await rpc("saya"); } catch (e) { st.me = null; toast("Profil gagal dimuat: " + pesanError(e), "bad"); }
      }
    } catch (e) {
      loading(false);
      $("#tableBody").innerHTML = `<tr><td style="padding:40px;text-align:left">Tidak dapat memuat Pesan Ruang: ${esc(pesanError(e))}</td></tr>`;
      return;
    }
    try { const m = sessionStorage.getItem("pesanruang.tampilan"); st.mode = st.me && st.me.admin && m === "pengguna" ? m : null; } catch (_) { st.mode = null; }
    renderHeader();
    terapkanMode();
    window.PR.libur().then((d) => { st.libur = d; renderKalender(); });
    await segarkan();
    MyDTGD.db.auth.onAuthStateChange((ev) => { if (ev === "SIGNED_OUT") location.reload(); });
    // penyegaran otomatis (layar TV/kantor): tiap 2 menit bila tidak ada jendela terbuka; garis waktu tiap menit
    setInterval(async () => {
      if (adaModal() || document.hidden) return;
      const hariBaru = iso(new Date()) !== st.hariTerakhir;
      st.hariTerakhir = iso(new Date());
      if (hariBaru && st.ikutHariIni) { st.selected = new Date(); st.viewDate = new Date(st.selected.getFullYear(), st.selected.getMonth(), 1); }
      await Agenda.muatUlangSemua().catch(() => {});
      renderKalender(); renderTabel();
    }, 120000);
    st.hariTerakhir = iso(new Date());
    st.ikutHariIni = true;
    setInterval(updateTimeMarker, 60000);
    document.addEventListener("visibilitychange", () => { if (!document.hidden && !adaModal()) Agenda.muatUlangSemua().then(() => { renderKalender(); renderTabel(); }).catch(() => {}); });
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
