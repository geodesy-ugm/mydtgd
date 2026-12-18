const UJIANTESIS_ADMIN_EMAILS = ["afiat@ugm.ac.id"];

// Helper: Mengubah format tanggal Indonesia (DD Bulan YYYY) menjadi timestamp untuk keperluan sorting
function parseIndonesianDate(dateStr) {
    if (!dateStr) return 0;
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

async function loadUjianTesisData() {
    const user = JSON.parse(sessionStorage.getItem("user"));
    const currentEmail = user.email.toLowerCase().trim();
    const isAdmin = UJIANTESIS_ADMIN_EMAILS.includes(currentEmail);

    const SHEET_ID = "1lg2tfyzMX99Ib-b5gZ31dGnHHqLHDpElQO22VMVaPbs";
    const API_KEY = "AIzaSyAIMaIBK9yuZFAqkMyx9cOl_o21ohWi588";
    const url = `https://sheets.googleapis.com/v4/spreadsheets/${SHEET_ID}/values/Sheet1?key=${API_KEY}`;

    const listContainer = document.getElementById("ujiantesisList");
    if (!listContainer) return;

    try {
        if (typeof window.loadSirismaData === 'function') {
            await window.loadSirismaData();
        }

        const res = await fetch(url);
        const data = await res.json();
        const rows = data.values?.slice(1) || []; // Data murni (Header baris 1 di-skip)

        // --- 1. RENDER DAFTAR UJIAN AKTIF (SIDANG AKHIR) ---
        const ujiantesisRows = rows.filter(r => r[0]?.trim().toLowerCase() === "sidang akhir");

        if (ujiantesisRows.length === 0) {
            listContainer.innerHTML = `<div class="alert alert-info">Tidak ada mahasiswa ujian Tesis.</div>`;
        } else {
            let html = `<div class="row g-3">`;
            let hasVisibleCard = false;        
            
            ujiantesisRows.forEach(r => {
                const [status, no, nama, nim, pembimbing] = r;
                            
                const COL_JUDUL_TESIS = 10;
                const judulTesis = r[COL_JUDUL_TESIS] || "";

                const COL_LINK = 15; 
                const linkGoogleDriveNaskahTesis = r[COL_LINK] || "";

                const COL_KETUA   = 136; // Indeks email Ketua EG
                const COL_PENGUJI1 = 137; // Indeks email P1 EH
                const COL_PENGUJI2 = 138; // Indeks email P2 EI

                const ketua   = r[COL_KETUA]   || "";
                const penguji1 = r[COL_PENGUJI1] || "";
                const penguji2 = r[COL_PENGUJI2] || "";

                const isKetua   = ketua.toLowerCase() === currentEmail;
                const isPenguji1 = penguji1.toLowerCase() === currentEmail;
                const isPenguji2 = penguji2.toLowerCase() === currentEmail;
                const isAdminHere = isAdmin;

                let role = null; let colCheck = null;
                if (isKetua) { role = "ketuaSidang"; colCheck = 98; } 
                else if (isPenguji1) { role = "penguji1"; colCheck = 109; } 
                else if (isPenguji2) { role = "penguji2"; colCheck = 120; } 
                else if (isAdminHere) { role = "admin"; colCheck = 98; } 
                else { return; }

                let hasBeenAssessed = false;
                let customStatusText = null; 

                if (role === "admin") {
                    const sudahKetua   = !!r[98];
                    const sudahPenguji1 = !!r[109];
                    const sudahPenguji2 = !!r[120];
                    hasBeenAssessed = (sudahKetua && sudahPenguji1 && sudahPenguji2); 
                    if (!hasBeenAssessed && (sudahKetua || sudahPenguji1 || sudahPenguji2)) {
                        customStatusText = "NILAI BELUM LENGKAP";
                    }
                    var statusDetailAdmin = `K:${sudahKetua?'✅':'❌'} P1:${sudahPenguji1?'✅':'❌'} P2:${sudahPenguji2?'✅':'❌'}`;
                } else if (colCheck !== null) {
                    hasBeenAssessed = !!r[colCheck]; 
                }

                const roleLabels = { "ketuaSidang": "Ketua Sidang", "penguji1": "Penguji 1", "penguji2": "Penguji 2", "admin": "Admin" };

                let statusColor = "#dc3545"; let bgColor = "#fff5f5"; let statusText = "BELUM DINILAI";
                if (hasBeenAssessed) { statusColor = "#28a745"; bgColor = "#e8f5e9"; statusText = "SUDAH DINILAI"; } 
                else if (customStatusText) { statusColor = "#fd7e14"; bgColor = "#fff8e6"; statusText = customStatusText; }

                hasVisibleCard = true;
                const judul = judulTesis;
                const encodedParams = new URLSearchParams({ nama, nim, pembimbing, judul, linkGoogleDriveNaskahTesis, role }).toString();

                const escapedJudul = judul ? judul.replace(/'/g, "\\'").replace(/"/g, '&quot;') : "";
                const niuParts = String(nim).split('/');
                const niu = niuParts.length > 1 ? niuParts[1] : nim;
                const isEndorsed = window.masterArtikelData && window.masterArtikelData.some(row => String(row[10]).includes(niu));

                html += `
                    <div class="col-md-6">
                        <div class="card shadow-sm h-100" style="border-top: 5px solid ${statusColor}; background-color: ${bgColor};">
                            <div class="card-body">
                                <div class="d-flex justify-content-between align-items-center mb-2">
                                    <span class="badge" style="background-color: ${statusColor};">${statusText}</span>
                                    <small class="text-muted fw-bold">
                                        ${role === "admin" ? statusDetailAdmin : `Sebagai: ${roleLabels[role] || role}`}
                                    </small>
                                </div>
                                <h5 class="card-title fw-bold">${nama} <small class="text-muted">(${nim})</small></h5>
                                <p class="card-text mb-1"><strong>Pembimbing:</strong> ${pembimbing}</p>
                                <p class="card-text mb-3"><em>${judul}</em></p>
                                
                                <div class="d-grid gap-2 d-md-block">
                                ${role !== "admin" ? (
                                    hasBeenAssessed ? `
                                        <button class="btn btn-success btn-sm shadow-sm" disabled>
                                            <i class="bi bi-lock-fill"></i> Nilai Terkunci
                                        </button>
                                    ` : `
                                        <a href="tesis/page_penilaianujiantesis.html?${encodedParams}" class="btn btn-primary btn-sm">
                                            <i class="bi bi-check-circle"></i> Lakukan Penilaian
                                        </a>
                                    `
                                ) : ""}

                                ${role === "ketuaSidang" || role === "admin" ? `
                                    <a href="tesis/page_beritaujiantesis.html?${encodedParams}" class="btn btn-outline-primary btn-sm shadow-sm">
                                        Buat Berita Acara
                                    </a>
                                    
                                    <button type="button" class="btn ${isEndorsed ? 'btn-warning' : 'btn-success'} btn-sm fw-bold ${isEndorsed ? 'text-dark' : 'text-white'} shadow-sm" 
                                        onclick="openEndorseModal('${nama.replace(/'/g, "\\'")}', '${nim}', '${escapedJudul}')">
                                        <i class="bi ${isEndorsed ? 'bi-pencil-square' : 'bi-journal-plus'} me-1"></i> ${isEndorsed ? 'Edit Endorse' : 'Endorse Artikel'}
                                    </button>
                                ` : ""}
                                </div>
                            </div>
                        </div>
                    </div>
                `;
            });
            html += `</div>`;

            if (!hasVisibleCard) {
                listContainer.innerHTML = `<div class="alert alert-info">Tidak ada mahasiswa Ujian Tesis yang ditugaskan kepada Anda.</div>`;
            } else {
                listContainer.innerHTML = html;
            }
        }

        // --- 2. RENDER HISTORY UJIAN TESIS ---
        let historyData = [];
        
        // rows adalah hasil slice(1) -> baris ke-2 Spreadsheet adalah index 0 di sini. 
        // Sebenarnya Tesis memilik 2 baris header, jadi index 0 di array 'rows' ini adalah baris ke-2 spreadsheet (header kedua). 
        // Agar aman, kita abaikan elemen pertama (yang mana merupakan header ke-2)
        const pureDataRows = rows.slice(1); 

        pureDataRows.forEach(r => {
            const nama = r[2] || ""; // Kolom C
            const nim = r[3] || "";  // Kolom D
            const tglUjian = r[17] || ""; // Kolom R

            const ketuaEmail = (r[136] || "").toLowerCase().trim(); // Kolom EG
            const p1Email = (r[137] || "").toLowerCase().trim();    // Kolom EH
            const p2Email = (r[138] || "").toLowerCase().trim();    // Kolom EI

            let historyRole = "";
            let isDone = false;

            // Jika bertugas sebagai examiner AND nilainya sudah masuk
            if (ketuaEmail === currentEmail && !!r[98]) { historyRole = "Ketua Sidang"; isDone = true; } // Kolom CW
            else if (p1Email === currentEmail && !!r[109]) { historyRole = "Penguji 1"; isDone = true; } // Kolom DH
            else if (p2Email === currentEmail && !!r[120]) { historyRole = "Penguji 2"; isDone = true; } // Kolom DS

            if (isDone) {
                historyData.push({ nama, nim, tglUjian, role: historyRole });
            }
        });

        // Urutkan History berdasarkan Tanggal Ujian (Terbaru di atas)
        historyData.sort((a, b) => parseIndonesianDate(b.tglUjian) - parseIndonesianDate(a.tglUjian));

        // Inject HTML untuk Collapsible History
        if (!document.getElementById("historySectionTesis")) {
            let historyHtml = `
                <div class="mt-5" id="historySectionTesis">
                    <button class="btn btn-secondary w-100 d-flex justify-content-between align-items-center shadow-sm" type="button" data-bs-toggle="collapse" data-bs-target="#collapseHistoryTesis" aria-expanded="false" aria-controls="collapseHistoryTesis">
                        <span class="fw-bold fs-5"><i class="bi bi-clock-history"></i> History Ujian Tesis</span>
                        <i class="bi bi-chevron-down fw-bold"></i>
                    </button>
                    <div class="collapse mt-3" id="collapseHistoryTesis">
                        <div class="card card-body shadow-sm">
                            
                            <!-- Search & Filter Controls -->
                            <div class="row mb-3">
                                <div class="col-md-8 mb-2">
                                    <div class="input-group">
                                        <span class="input-group-text bg-white"><i class="bi bi-search"></i></span>
                                        <input type="text" id="searchHistoryTesis" class="form-control" placeholder="Cari NIM, Nama, atau Tanggal Ujian...">
                                    </div>
                                </div>
                                <div class="col-md-4 mb-2">
                                    <select id="filterRoleHistoryTesis" class="form-select">
                                        <option value="">Semua Peran</option>
                                        <option value="Ketua Sidang">Ketua Sidang</option>
                                        <option value="Penguji 1">Penguji 1</option>
                                        <option value="Penguji 2">Penguji 2</option>
                                    </select>
                                </div>
                            </div>

                            <!-- Table Container -->
                            <div class="table-responsive">
                                <table class="table table-bordered table-hover align-middle mb-0">
                                    <thead class="table-light text-center">
                                        <tr>
                                            <th>No</th>
                                            <th>NIM</th>
                                            <th>Nama</th>
                                            <th>Tanggal Ujian</th>
                                            <th>Menguji Sebagai</th>
                                            <th>Aksi</th>
                                        </tr>
                                    </thead>
                                    <tbody id="historyTableBodyTesis">
                                        <!-- Dirender oleh JS -->
                                    </tbody>
                                </table>
                            </div>
                            
                            <!-- Pagination Controls -->
                            <div class="d-flex justify-content-between align-items-center mt-3">
                                <small id="historyPageInfoTesis" class="text-muted"></small>
                                <nav>
                                    <ul class="pagination pagination-sm mb-0" id="historyPaginationTesis">
                                        <!-- Dirender oleh JS -->
                                    </ul>
                                </nav>
                            </div>

                        </div>
                    </div>
                </div>
            `;
            
            listContainer.insertAdjacentHTML('afterend', historyHtml);

            // --- LOGIKA FILTER, SEARCH, & PAGINATION ---
            let currentPage = 1;
            const rowsPerPage = 10;

            function renderHistoryTableTesis() {
                const searchQuery = document.getElementById("searchHistoryTesis").value.toLowerCase();
                const filterRole = document.getElementById("filterRoleHistoryTesis").value;

                let filteredData = historyData.filter(h => {
                    const matchSearch = h.nama.toLowerCase().includes(searchQuery) || 
                                        h.nim.toLowerCase().includes(searchQuery) || 
                                        (h.tglUjian || "").toLowerCase().includes(searchQuery);
                    const matchRole = filterRole === "" || h.role === filterRole;
                    return matchSearch && matchRole;
                });

                const totalPages = Math.ceil(filteredData.length / rowsPerPage) || 1;
                if (currentPage > totalPages) currentPage = totalPages;
                
                const startIndex = (currentPage - 1) * rowsPerPage;
                const endIndex = startIndex + rowsPerPage;
                const paginatedData = filteredData.slice(startIndex, endIndex);

                const tbody = document.getElementById("historyTableBodyTesis");
                if (filteredData.length === 0) {
                    tbody.innerHTML = `<tr><td colspan="6" class="text-center text-muted">Tidak ada data history tesis yang sesuai.</td></tr>`;
                } else {
                    let tbodyHtml = "";
                    paginatedData.forEach((h, index) => {
                        const globalIndex = startIndex + index + 1;
                        tbodyHtml += `
                            <tr>
                                <td class="text-center">${globalIndex}</td>
                                <td class="text-center">${h.nim}</td>
                                <td class="fw-bold">${h.nama}</td>
                                <td class="text-center">${h.tglUjian || "-"}</td>
                                <td class="text-center"><span class="badge bg-info text-dark">${h.role}</span></td>
                                <td class="text-center">
                                    <button class="btn btn-outline-primary btn-sm" onclick="showCatatanRevisiTesis('${h.nim}', '${h.nama.replace(/'/g, "\\'")}', '${h.tglUjian}')">
                                        <i class="bi bi-file-earmark-text"></i> Lihat Catatan
                                    </button>
                                </td>
                            </tr>
                        `;
                    });
                    tbody.innerHTML = tbodyHtml;
                }

                const textAwal = filteredData.length > 0 ? startIndex + 1 : 0;
                const textAkhir = Math.min(endIndex, filteredData.length);
                document.getElementById("historyPageInfoTesis").innerText = `Menampilkan ${textAwal} - ${textAkhir} dari ${filteredData.length} data`;
                
                const paginationUl = document.getElementById("historyPaginationTesis");
                let paginationHtml = `
                    <li class="page-item ${currentPage === 1 ? 'disabled' : ''}">
                        <button class="page-link" onclick="changeHistoryPageTesis(${currentPage - 1})">Prev</button>
                    </li>
                `;
                
                for (let i = 1; i <= totalPages; i++) {
                    if (totalPages > 5) {
                        if (i === 1 || i === totalPages || (i >= currentPage - 1 && i <= currentPage + 1)) {
                            paginationHtml += `<li class="page-item ${i === currentPage ? 'active' : ''}"><button class="page-link" onclick="changeHistoryPageTesis(${i})">${i}</button></li>`;
                        } else if (i === currentPage - 2 || i === currentPage + 2) {
                            paginationHtml += `<li class="page-item disabled"><span class="page-link">...</span></li>`;
                        }
                    } else {
                        paginationHtml += `<li class="page-item ${i === currentPage ? 'active' : ''}"><button class="page-link" onclick="changeHistoryPageTesis(${i})">${i}</button></li>`;
                    }
                }

                paginationHtml += `
                    <li class="page-item ${currentPage === totalPages ? 'disabled' : ''}">
                        <button class="page-link" onclick="changeHistoryPageTesis(${currentPage + 1})">Next</button>
                    </li>
                `;
                paginationUl.innerHTML = paginationHtml;
            }

            window.changeHistoryPageTesis = function(newPage) {
                currentPage = newPage;
                renderHistoryTableTesis();
            };

            document.getElementById("searchHistoryTesis").addEventListener("input", () => {
                currentPage = 1;
                renderHistoryTableTesis();
            });
            document.getElementById("filterRoleHistoryTesis").addEventListener("change", () => {
                currentPage = 1;
                renderHistoryTableTesis();
            });

            renderHistoryTableTesis();
        }

        // Inject HTML untuk Modal Revisi
        if (!document.getElementById("revisiModalTesis")) {
            const modalHtml = `
            <div class="modal fade" id="revisiModalTesis" tabindex="-1" aria-hidden="true">
                <div class="modal-dialog modal-lg modal-dialog-centered modal-dialog-scrollable">
                    <div class="modal-content">
                        <div class="modal-header bg-primary text-white">
                            <h5 class="modal-title"><i class="bi bi-journal-text me-2"></i>Catatan Revisi Ujian Tesis</h5>
                            <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Close"></button>
                        </div>
                        <div class="modal-body">
                            <div id="revisiLoadingTesis" class="text-center py-5">
                                <div class="spinner-border text-primary mb-3" style="width: 3rem; height: 3rem;" role="status"></div>
                                <h6 class="text-muted">Memuat catatan dari database...</h6>
                            </div>
                            <div id="revisiContentTesis" style="display:none;">
                                <table class="table table-borderless table-sm mb-4 w-auto">
                                    <tr><td class="fw-bold text-muted">Nama</td><td>:</td><td id="revModalNamaTesis" class="fw-bold"></td></tr>
                                    <tr><td class="fw-bold text-muted">NIM</td><td>:</td><td id="revModalNimTesis"></td></tr>
                                    <tr><td class="fw-bold text-muted">Tanggal Ujian</td><td>:</td><td id="revModalTglTesis"></td></tr>
                                </table>
                                <h6 class="fw-bold text-primary border-bottom border-2 border-primary pb-2 mb-3">Detail Catatan</h6>
                                
                                <div class="mb-3">
                                    <span class="fw-bold text-secondary d-block mb-1">Catatan Revisi Judul:</span>
                                    <div class="p-3 bg-light border rounded text-dark" id="revJudulTesis"></div>
                                </div>
                                <div class="mb-3">
                                    <span class="fw-bold text-secondary d-block mb-1">Catatan Revisi Metode Penulisan:</span>
                                    <div class="p-3 bg-light border rounded text-dark" id="revMetodeTesis"></div>
                                </div>
                                <div class="mb-3">
                                    <span class="fw-bold text-secondary d-block mb-1">Catatan Revisi Teknik Penulisan:</span>
                                    <div class="p-3 bg-light border rounded text-dark" id="revTeknikTesis"></div>
                                </div>
                                <div class="mb-3">
                                    <span class="fw-bold text-secondary d-block mb-1">Saran-Saran Lain:</span>
                                    <div class="p-3 bg-light border rounded text-dark" id="revSaranTesis"></div>
                                </div>
                            </div>
                        </div>
                        <div class="modal-footer bg-light">
                            <button type="button" class="btn btn-secondary" data-bs-dismiss="modal">Tutup</button>
                        </div>
                    </div>
                </div>
            </div>
            `;
            document.body.insertAdjacentHTML('beforeend', modalHtml);
        }

    } catch (err) {
        console.error("Error loading ujian tesis data:", err);
        if (listContainer) {
            listContainer.innerHTML = `<div class="alert alert-danger">Gagal memuat data ujian Tesis.</div>`;
        }
    }
}

// Fungsi global untuk membuka Modal Catatan Revisi Tesis
window.showCatatanRevisiTesis = async function(nim, nama, tgl) {
    const modal = new bootstrap.Modal(document.getElementById('revisiModalTesis'));
    document.getElementById('revModalNamaTesis').textContent = nama;
    document.getElementById('revModalNimTesis').textContent = nim;
    document.getElementById('revModalTglTesis').textContent = tgl || "-";
    
    document.getElementById('revisiContentTesis').style.display = 'none';
    document.getElementById('revisiLoadingTesis').style.display = 'block';
    modal.show();

    const REV_SHEET_ID = "1IP2mLls1v7S9O0jqqawqzf2Nm85cLBDAjkBesSFw7Nw";
    const API_KEY = "AIzaSyAIMaIBK9yuZFAqkMyx9cOl_o21ohWi588"; 
    const url = `https://sheets.googleapis.com/v4/spreadsheets/${REV_SHEET_ID}/values/Sheet1?key=${API_KEY}`;

    try {
        const res = await fetch(url);
        const data = await res.json();
        // File revisi Tesis juga memiliki 2 baris header
        const rows = data.values?.slice(2) || []; 

        const row = rows.find(r => r[2] && r[2].toString().trim() === nim.trim()); // NIM di Kolom C

        if (row) {
            document.getElementById('revJudulTesis').innerHTML = (row[10] || "<em>- Tidak ada catatan -</em>").replace(/\n/g, '<br>'); // Kolom K
            document.getElementById('revMetodeTesis').innerHTML = (row[11] || "<em>- Tidak ada catatan -</em>").replace(/\n/g, '<br>'); // Kolom L
            document.getElementById('revTeknikTesis').innerHTML = (row[12] || "<em>- Tidak ada catatan -</em>").replace(/\n/g, '<br>'); // Kolom M
            document.getElementById('revSaranTesis').innerHTML = (row[13] || "<em>- Tidak ada catatan -</em>").replace(/\n/g, '<br>'); // Kolom N
        } else {
            const emptyText = "<em>Data revisi untuk mahasiswa ini belum diisi atau tidak ditemukan.</em>";
            document.getElementById('revJudulTesis').innerHTML = emptyText;
            document.getElementById('revMetodeTesis').innerHTML = emptyText;
            document.getElementById('revTeknikTesis').innerHTML = emptyText;
            document.getElementById('revSaranTesis').innerHTML = emptyText;
        }
    } catch (err) {
        console.error("Gagal menarik catatan revisi tesis:", err);
        document.getElementById('revJudulTesis').innerHTML = "<span class='text-danger'>Gagal memuat data karena error jaringan.</span>";
        document.getElementById('revMetodeTesis').innerHTML = "-";
        document.getElementById('revTeknikTesis').innerHTML = "-";
        document.getElementById('revSaranTesis').innerHTML = "-";
    } finally {
        document.getElementById('revisiLoadingTesis').style.display = 'none';
        document.getElementById('revisiContentTesis').style.display = 'block';
    }
}