const ADMIN_EMAILS = [
    "afiat@ugm.ac.id",
    "helmy@ugm.ac.id",
    "calvin.wijaya@mail.ugm.ac.id",
    "cecep.pratama@ugm.ac.id",
    "herisutanta@ugm.ac.id",
    "madeandi@ugm.ac.id"
];

// State Global untuk Data, Sort, dan Pagination
let globalRekapSkripsiData = [];
let currentPageSkripsi = 1;
const rowsPerPageSkripsi = 10;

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

// Fungsi untuk memasang Event Listener pada fitur Search dan Sort
function setupRekapSkripsiEventListeners() {
    const searchInput = document.getElementById("searchSkripsi");
    const sortInput = document.getElementById("sortSkripsi");

    if (searchInput) {
        searchInput.addEventListener("input", () => {
            currentPageSkripsi = 1; // Reset ke halaman 1 tiap kali mencari
            renderRekapSkripsiTable();
        });
    }
    if (sortInput) {
        sortInput.addEventListener("change", () => {
            currentPageSkripsi = 1;
            renderRekapSkripsiTable();
        });
    }
}

async function loadRekapSkripsiData() {
    const listContainer = document.getElementById("rekapskripsiList");
    if (!listContainer) return; // Gembok SPA: Pastikan elemen ada

    const user = JSON.parse(sessionStorage.getItem("user"));
    if (!user) return;

    const currentEmail = user.email.toLowerCase().trim();
    const isAdmin = ADMIN_EMAILS.includes(currentEmail);

    const SHEET_ID = "1THmInPem3cxfB1kJJifuC4C1MMi4cPH3zlFN20grBJA";
    const API_KEY = "AIzaSyAIMaIBK9yuZFAqkMyx9cOl_o21ohWi588";
    const url = `https://sheets.googleapis.com/v4/spreadsheets/${SHEET_ID}/values/Sheet1?key=${API_KEY}`;

    try {
        const res = await fetch(url);
        const data = await res.json();
        const rows = data.values?.slice(1) || [];
        const validStatuses = ["selesai", "seminar akhir"];
        
        const COL_KETUA = 97;
        const COL_PENGUJI1 = 98;
        const COL_PENGUJI2 = 99;

        const rekapskripsiRows = rows.filter(r => {
            const status = r[0]?.trim().toLowerCase();
            if (!validStatuses.includes(status)) return false;
            if (isAdmin) return true;
            const ketua = (r[COL_KETUA] || "").toLowerCase();
            if (ketua === currentEmail) return true;
            return false;
        });

        let userRole = null;

        // PRIORITAS Hak Akses
        if (isAdmin) {
            userRole = "admin";
        } else {
            for (const r of rekapskripsiRows) {
                const ketua = (r[COL_KETUA] || "").toLowerCase();
                const penguji1 = (r[COL_PENGUJI1] || "").toLowerCase();
                const penguji2 = (r[COL_PENGUJI2] || "").toLowerCase();

                if (ketua === currentEmail) {
                    userRole = "ketuaSidang";
                    break;
                }
                if (penguji1 === currentEmail || penguji2 === currentEmail) {
                    userRole = "penguji";
                }
            }
        }

        // Validasi akses
        if (userRole === "penguji") {
            listContainer.innerHTML = `
                <div class="alert alert-warning">
                    Anda terdaftar sebagai <strong>Penguji</strong>.
                    Menu rekapitulasi nilai hanya dapat diakses oleh
                    <strong>Ketua Sidang</strong> atau <strong>Administrator</strong>.
                </div>
            `;
            return;
        }

        if (userRole !== "ketuaSidang" && userRole !== "admin") {
            listContainer.innerHTML = `
                <div class="alert alert-info">Anda tidak memiliki hak akses ke menu ini.</div>
            `;
            return;
        }

        if (rekapskripsiRows.length === 0) {
            listContainer.innerHTML = `<div class="alert alert-info">Belum ada mahasiswa yang selesai ujian skripsi.</div>`;
            return;
        }

        // Ekstrak data dan masukkan ke array global
        globalRekapSkripsiData = rekapskripsiRows.map((r) => {
            const [status, no, nama, nim, pembimbing, judulProposal, ketuaSidangProposal, penguji1Proposal, penguji2Proposal, linkGDriveProposal, judulskripsi] = r;
            const tglUjian = r[46] || ""; // Kolom AU (Tanggal Seminar Akhir)
            
            const encodedParams = new URLSearchParams({ nama, nim, pembimbing, judulProposal, judulskripsi, role: userRole }).toString();
            
            return { nama, nim, pembimbing, judulskripsi, tglUjian, encodedParams };
        });

        // SORT DEFAULT: Urutkan berdasarkan Tanggal Sidang Terbaru
        globalRekapSkripsiData.sort((a, b) => parseIndonesianDate(b.tglUjian) - parseIndonesianDate(a.tglUjian));

        // Inject Struktur HTML (Search, Sort, Tabel, Pagination)
        listContainer.innerHTML = `
            <!-- Filter Controls -->
            <div class="card shadow-sm mb-4 border-0 bg-white">
                <div class="card-body">
                    <div class="row g-3 align-items-center">
                        <div class="col-md-6">
                            <div class="input-group">
                                <span class="input-group-text bg-light"><i class="bi bi-search"></i></span>
                                <input type="text" id="searchSkripsi" class="form-control" placeholder="Cari Nama atau NIM Mahasiswa...">
                            </div>
                        </div>
                        <div class="col-md-6">
                            <select id="sortSkripsi" class="form-select">
                                <option value="tgl-baru">Urut Tanggal Sidang Terbaru (Default)</option>
                                <option value="tgl-lama">Urut Tanggal Sidang Terlama</option>
                                <option value="nama-asc">Urut Abjad Nama A ke Z</option>
                                <option value="nama-desc">Urut Abjad Nama Z ke A</option>
                            </select>
                        </div>
                    </div>
                </div>
            </div>

            <!-- Table Container -->
            <div class="table-responsive shadow-sm rounded bg-white">
                <table class="table table-bordered table-striped align-middle table-hover mb-0">
                    <thead class="table-primary text-center">
                        <tr>
                            <th style="width: 5%">No</th>
                            <th style="width: 20%">Nama</th>
                            <th style="width: 10%">NIM</th>
                            <th style="width: 15%">Pembimbing</th>
                            <th style="width: 20%">Judul Skripsi</th>
                            <th style="width: 15%">Tanggal Sidang</th>
                            <th style="width: 15%">Aksi</th>
                        </tr>
                    </thead>
                    <tbody id="tbodyRekapSkripsi">
                        <!-- Dirender oleh JS -->
                    </tbody>
                </table>
            </div>

            <!-- Pagination & Info -->
            <div class="d-flex justify-content-between align-items-center mt-3">
                <small id="pageInfoSkripsi" class="text-muted"></small>
                <nav>
                    <ul class="pagination pagination-sm mb-0" id="paginationSkripsi">
                        <!-- Dirender oleh JS -->
                    </ul>
                </nav>
            </div>
            
            <div id="noDataAlertSkripsi" class="alert alert-warning mt-3 text-center" style="display:none;">
                Tidak ada data yang cocok dengan kriteria pencarian.
            </div>
        `;

        // Pasang Event Listeners setelah elemen di-inject
        setupRekapSkripsiEventListeners();

        // Render tabel pertama kali
        renderRekapSkripsiTable();

    } catch (err) {
        console.error("Error loading rekap skripsi data:", err);
        listContainer.innerHTML = `<div class="alert alert-danger">Gagal memuat data rekap Skripsi.</div>`;
    }
}

// Fungsi Render Tabel dengan Filter & Pagination
function renderRekapSkripsiTable() {
    const tbody = document.getElementById("tbodyRekapSkripsi");
    const noDataAlert = document.getElementById("noDataAlertSkripsi");
    if (!tbody) return;

    const searchQuery = document.getElementById("searchSkripsi").value.toLowerCase();
    const sortData = document.getElementById("sortSkripsi").value;

    // 1. Filter Data
    let filteredData = globalRekapSkripsiData.filter(item => {
        return item.nama.toLowerCase().includes(searchQuery) || item.nim.toLowerCase().includes(searchQuery);
    });

    // 2. Sort Data
    if (sortData === "nama-asc") {
        filteredData.sort((a, b) => a.nama.localeCompare(b.nama));
    } else if (sortData === "nama-desc") {
        filteredData.sort((a, b) => b.nama.localeCompare(a.nama));
    } else if (sortData === "tgl-baru") {
        filteredData.sort((a, b) => parseIndonesianDate(b.tglUjian) - parseIndonesianDate(a.tglUjian));
    } else if (sortData === "tgl-lama") {
        filteredData.sort((a, b) => parseIndonesianDate(a.tglUjian) - parseIndonesianDate(b.tglUjian));
    }

    // 3. Kalkulasi Pagination
    const totalPages = Math.ceil(filteredData.length / rowsPerPageSkripsi) || 1;
    if (currentPageSkripsi > totalPages) currentPageSkripsi = totalPages;
    
    const startIndex = (currentPageSkripsi - 1) * rowsPerPageSkripsi;
    const endIndex = startIndex + rowsPerPageSkripsi;
    const paginatedData = filteredData.slice(startIndex, endIndex);

    // 4. Render Body
    tbody.innerHTML = "";
    const tableResponsive = tbody.closest('.table-responsive');

    if (filteredData.length === 0) {
        if (noDataAlert) noDataAlert.style.display = "block";
        if (tableResponsive) tableResponsive.style.display = "none";
    } else {
        if (noDataAlert) noDataAlert.style.display = "none";
        if (tableResponsive) tableResponsive.style.display = "block";

        paginatedData.forEach((item, index) => {
            const globalIndex = startIndex + index + 1;
            const tr = document.createElement("tr");
            tr.innerHTML = `
                <td class="text-center">${globalIndex}</td>
                <td class="fw-bold">${item.nama}</td>
                <td class="text-center">${item.nim}</td>
                <td>${item.pembimbing}</td>
                <td><small><em>${item.judulskripsi}</em></small></td>
                <td class="text-center">${item.tglUjian || "-"}</td>
                <td class="text-center">
                    <a href="skripsi/page_rekapskripsi.html?${item.encodedParams}" class="btn btn-primary btn-sm w-100">
                        <i class="bi bi-card-checklist"></i> Lihat Nilai
                    </a>
                </td>
            `;
            tbody.appendChild(tr);
        });
    }

    // 5. Render Pagination Info & Buttons
    const textAwal = filteredData.length > 0 ? startIndex + 1 : 0;
    const textAkhir = Math.min(endIndex, filteredData.length);
    document.getElementById("pageInfoSkripsi").innerText = `Menampilkan ${textAwal} - ${textAkhir} dari ${filteredData.length} data`;
    
    const paginationUl = document.getElementById("paginationSkripsi");
    let paginationHtml = `
        <li class="page-item ${currentPageSkripsi === 1 ? 'disabled' : ''}">
            <button class="page-link" onclick="changePageSkripsi(${currentPageSkripsi - 1})">Prev</button>
        </li>
    `;
    
    for (let i = 1; i <= totalPages; i++) {
        if (totalPages > 5) {
            if (i === 1 || i === totalPages || (i >= currentPageSkripsi - 1 && i <= currentPageSkripsi + 1)) {
                paginationHtml += `<li class="page-item ${i === currentPageSkripsi ? 'active' : ''}"><button class="page-link" onclick="changePageSkripsi(${i})">${i}</button></li>`;
            } else if (i === currentPageSkripsi - 2 || i === currentPageSkripsi + 2) {
                paginationHtml += `<li class="page-item disabled"><span class="page-link">...</span></li>`;
            }
        } else {
            paginationHtml += `<li class="page-item ${i === currentPageSkripsi ? 'active' : ''}"><button class="page-link" onclick="changePageSkripsi(${i})">${i}</button></li>`;
        }
    }

    paginationHtml += `
        <li class="page-item ${currentPageSkripsi === totalPages ? 'disabled' : ''}">
            <button class="page-link" onclick="changePageSkripsi(${currentPageSkripsi + 1})">Next</button>
        </li>
    `;
    paginationUl.innerHTML = paginationHtml;
}

// Fungsi Pindah Halaman Pagination
window.changePageSkripsi = function(newPage) {
    currentPageSkripsi = newPage;
    renderRekapSkripsiTable();
};

// Pastikan inisialisasi berjalan otomatis jika dipanggil SPA
// Hal ini mencegah error null listener yang terjadi di page lain.
function initRekapSkripsi() {
    // Kita panggil fetch yang sudah diatur listenernya di dalam.
    loadRekapSkripsiData();
}

// Langsung jalankan inisialisasi
initRekapSkripsi();