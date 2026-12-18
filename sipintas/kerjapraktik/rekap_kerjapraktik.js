let globalRekapData = []; 
let isAdminGlobal = false;

// Helper: Mengubah format tanggal Indonesia menjadi timestamp untuk sorting
function parseIndonesianDate(dateStr) {
    if (!dateStr || dateStr === "-") return 0;
    const months = { "januari":0, "februari":1, "maret":2, "april":3, "mei":4, "juni":5, "juli":6, "agustus":7, "september":8, "oktober":9, "november":10, "desember":11 };
    const parts = dateStr.split(" ");
    if (parts.length >= 3) {
        const d = parseInt(parts[0]);
        const m = months[parts[1].toLowerCase()];
        const y = parseInt(parts[2]);
        if (!isNaN(d) && m !== undefined && !isNaN(y)) {
            return new Date(y, m, d).getTime();
        }
    }
    return new Date(dateStr).getTime() || 0;
}

// FUNGSI BARU: Pasang sensor deteksi ketikan setelah elemen disuntikkan oleh dashboard.js
function setupRekapKPEventListeners() {
    const searchInput = document.getElementById("searchNamaNIM");
    const sortInput = document.getElementById("sortData");
    const btnResetFilter = document.getElementById("btnResetFilter");

    // Menggunakan .oninput & .onchange agar tidak terjadi penumpukan listener (duplicate events)
    if (searchInput) {
        searchInput.oninput = renderTableKP;
    }
    if (sortInput) {
        sortInput.onchange = renderTableKP;
    }
    if (btnResetFilter) {
        btnResetFilter.onclick = () => {
            if (searchInput) searchInput.value = "";
            if (sortInput) sortInput.value = "";
            renderTableKP();
        };
    }
}

async function loadRekapKPData() {
    const listContainer = document.getElementById("rekapKpContainer");
    if (!listContainer) return; // Berhenti jika tidak berada di page rekap KP

    // PASANG LISTENER SEKARANG KARENA ELEMEN HTML-NYA SUDAH ADA DI LAYAR
    setupRekapKPEventListeners();

    const user = JSON.parse(sessionStorage.getItem("user"));
    if (!user) return; 
    
    const currentEmail = user.email.toLowerCase().trim();
    const isAdmin = KP_ADMIN_EMAILS.includes(currentEmail);
    isAdminGlobal = isAdmin;

    const SHEET_ID = "1oGXhRIAonDGN4MCLLbhAKcNef-VYNVTimPw6fP-BKJM";
    const API_KEY = "AIzaSyAIMaIBK9yuZFAqkMyx9cOl_o21ohWi588";
    const url = `https://sheets.googleapis.com/v4/spreadsheets/${SHEET_ID}/values/Sheet1?key=${API_KEY}`;

    try {
        const res = await fetch(url);
        const data = await res.json();
        
        const rows = data.values?.slice(3) || []; 
        globalRekapData = []; // Reset array

        rows.forEach((r) => {
            const nama = r[1] || "";
            const nim = r[2] || "";
            const pembimbing = r[5] || "";
            const instansiKP = r[14] || "-";
            const tanggalPenilaian = r[20] || "-"; // Ekstrak Tanggal Penilaian Dosen
            const email_pembimbing = (r[46] || "").toLowerCase().trim();

            const isDinilaiGeodesi = !!r[22]; 
            const isDinilaiInstansi = !!r[32]; 

            if (!isDinilaiGeodesi || !isDinilaiInstansi) return;
            if (!isAdmin && email_pembimbing !== currentEmail) return;

            const rerataGeodesi = parseFloat(r[28]) || 0;
            const rerataInstansi = parseFloat(r[40]) || 0;
            const nilaiAkhir = parseFloat(r[43]) || 0;
            const nilaiHuruf = r[44] || "-";

            globalRekapData.push({
                nama, nim, pembimbing, instansiKP, tanggalPenilaian,
                rerataGeodesi, rerataInstansi, nilaiAkhir, nilaiHuruf
            });
        });

        // Sembunyikan Loading
        const loadingEl = document.getElementById("loadingRekapKp");
        if (loadingEl) loadingEl.style.display = "none";
        
        const contentEl = document.getElementById("rekapKpContent");

        if (globalRekapData.length === 0) {
            if (listContainer) {
                listContainer.innerHTML = `
                    <div class="alert alert-info">
                        Belum ada data rekapitulasi kelompok Kerja Praktik yang telah selesai dinilai sepenuhnya ${isAdmin ? '' : 'dibawah bimbingan Anda'}.
                    </div>
                `;
            }
        } else {
            if (contentEl) contentEl.style.display = "block";
            renderTableKP(); // Render pertama kali dengan data penuh
        }

    } catch (err) {
        console.error("Error loading rekap KP data:", err);
        if (listContainer) {
            listContainer.innerHTML = `<div class="alert alert-danger">Terjadi kesalahan saat memuat data rekapitulasi.</div>`;
        }
    }
}

function renderTableKP() {
    const tbody = document.getElementById("tabelRekapKp");
    const noDataAlert = document.getElementById("noDataAlert");
    if (!tbody) return;

    // Ambil elemen filter
    const searchInput = document.getElementById("searchNamaNIM");
    const sortInput = document.getElementById("sortData");
    
    const searchNamaNIM = searchInput ? searchInput.value.toLowerCase() : "";
    const sortData = sortInput ? sortInput.value : "";

    // 1. Proses Filtering (Nama & NIM)
    let filteredData = globalRekapData.filter(item => {
        return item.nama.toLowerCase().includes(searchNamaNIM) || item.nim.toLowerCase().includes(searchNamaNIM);
    });

    // 2. Proses Sorting 
    if (sortData === "nama-asc") {
        filteredData.sort((a, b) => a.nama.localeCompare(b.nama));
    } else if (sortData === "nama-desc") {
        filteredData.sort((a, b) => b.nama.localeCompare(a.nama));
    } else if (sortData === "nim-asc") {
        filteredData.sort((a, b) => a.nim.localeCompare(b.nim));
    } else if (sortData === "nim-desc") {
        filteredData.sort((a, b) => b.nim.localeCompare(a.nim));
    } else if (sortData === "tgl-baru") {
        filteredData.sort((a, b) => parseIndonesianDate(b.tanggalPenilaian) - parseIndonesianDate(a.tanggalPenilaian));
    } else if (sortData === "tgl-lama") {
        filteredData.sort((a, b) => parseIndonesianDate(a.tanggalPenilaian) - parseIndonesianDate(b.tanggalPenilaian));
    }

    // 3. Render ke HTML
    tbody.innerHTML = "";
    
    const tableResponsive = tbody.closest('.table-responsive');

    if (filteredData.length === 0) {
        if (noDataAlert) noDataAlert.style.display = "block";
        if (tableResponsive) tableResponsive.style.display = "none";
    } else {
        if (noDataAlert) noDataAlert.style.display = "none";
        if (tableResponsive) tableResponsive.style.display = "block";

        filteredData.forEach((item, index) => {
            const tr = document.createElement("tr");
            tr.innerHTML = `
                <td class="text-center">${index + 1}</td>
                <td class="fw-bold">${item.nama}</td>
                <td class="text-center">${item.nim}</td>
                <td>${item.pembimbing}</td>
                <td>${item.instansiKP}</td>
                <td class="text-center"><small>${item.tanggalPenilaian}</small></td> 
                <td class="text-center">${item.rerataGeodesi.toFixed(2)}</td>
                <td class="text-center">${item.rerataInstansi.toFixed(2)}</td>
                <td class="text-center fw-bold text-primary">${item.nilaiAkhir.toFixed(2)}</td>
                <td class="text-center fw-bold fs-5">${item.nilaiHuruf}</td>
            `;
            tbody.appendChild(tr);
        });
    }
}