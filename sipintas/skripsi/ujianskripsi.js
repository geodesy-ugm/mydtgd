const UJIANSKRIPSI_ADMIN_EMAILS = ["helmy@ugm.ac.id"];
let globalMasterSkripsiRows = [];

// Helper: Mengubah format tanggal Indonesia (DD Bulan YYYY) menjadi timestamp untuk keperluan sorting (pengurutan)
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

async function loadUjianSkripsiData() {
    const user = JSON.parse(sessionStorage.getItem("user"));
    const currentEmail = user.email.toLowerCase().trim();
    const isAdmin = UJIANSKRIPSI_ADMIN_EMAILS.includes(currentEmail);

    const SHEET_ID = "1THmInPem3cxfB1kJJifuC4C1MMi4cPH3zlFN20grBJA";
    const API_KEY = "AIzaSyAIMaIBK9yuZFAqkMyx9cOl_o21ohWi588";
    const url = `https://sheets.googleapis.com/v4/spreadsheets/${SHEET_ID}/values/Sheet1?key=${API_KEY}`;

    // GEMBOK KEAMANAN AWAL
    const listContainer = document.getElementById("ujianSkripsiList");
    if (!listContainer) return;

    try {
        if (typeof window.loadSirismaData === 'function') {
            await window.loadSirismaData();
        }

        const res = await fetch(url);
        const data = await res.json();
        const rows = data.values?.slice(1) || [];

        globalMasterSkripsiRows = rows;
        
        // --- 1. RENDER DAFTAR UJIAN AKTIF (SEMINAR AKHIR) ---
        const ujianSkripsiRows = rows.filter(r => r[0]?.trim().toLowerCase() === "seminar akhir");
        const currentContainer = document.getElementById("ujianSkripsiList");
        if (!currentContainer) return; 

        if (ujianSkripsiRows.length === 0) {
            currentContainer.innerHTML = `<div class="alert alert-info">Tidak ada mahasiswa seminar akhir skripsi yang aktif.</div>`;
        } else {
            let html = `<div class="row g-3">`;
            let hasVisibleCard = false;
            
            ujianSkripsiRows.forEach(r => {
                const [status, no, nama, nim, pembimbing, judulproposal] = r;

                const judulskripsi = r[10] || "";
                const linkGoogleDriveSkripsi = r[14] || "";
                const ketua = r[97] || ""; const penguji1 = r[98] || ""; const penguji2 = r[99] || "";

                let role = null; let colCheck = null;
                if (ketua.toLowerCase() === currentEmail) { role = "ketuaSidang"; colCheck = 48; } 
                else if (penguji1.toLowerCase() === currentEmail) { role = "penguji1"; colCheck = 62; } 
                else if (penguji2.toLowerCase() === currentEmail) { role = "penguji2"; colCheck = 76; } 
                else if (isAdmin) { role = "admin"; colCheck = 48; } 
                else { return; }

                let hasBeenAssessed = colCheck !== null ? !!r[colCheck] : false;
                if (role === "admin") {
                    hasBeenAssessed = !!r[48];
                    var statusDetailAdmin = `K:${!!r[48]?'✅':'❌'} P1:${!!r[62]?'✅':'❌'} P2:${!!r[76]?'✅':'❌'}`;
                }

                const roleLabels = { "ketuaSidang": "Ketua Sidang", "penguji1": "Penguji 1", "penguji2": "Penguji 2", "admin": "Admin" };
                const statusColor = hasBeenAssessed ? "#28a745" : "#dc3545"; 
                const bgColor = hasBeenAssessed ? "#e8f5e9" : "#fff5f5";    
                const statusText = hasBeenAssessed ? "SUDAH DINILAI" : "BELUM DINILAI";
                
                hasVisibleCard = true;            
                const encodedParams = new URLSearchParams({ nama, nim, pembimbing, judulproposal, judulskripsi, linkGoogleDriveSkripsi, role }).toString();
                const escapedJudul = judulskripsi ? judulskripsi.replace(/'/g, "\\'").replace(/"/g, '&quot;') : "";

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
                                <p class="card-text mb-3"><em>${judulskripsi}</em></p>
                                
                                <div class="d-grid gap-2 d-md-block">
                                ${role !== "admin" ? (
                                    hasBeenAssessed ? `
                                        <button class="btn btn-success btn-sm shadow-sm" disabled>
                                            <i class="bi bi-lock-fill"></i> Nilai Terkunci
                                        </button>
                                    ` : `
                                        <a href="skripsi/page_penilaianujianskripsi.html?${encodedParams}" class="btn btn-primary btn-sm shadow-sm">
                                            <i class="bi bi-check-circle"></i> Lakukan Penilaian
                                        </a>
                                    `
                                ) : ""}

                                ${(role === "ketuaSidang" || role === "admin") ? `
                                    <a href="skripsi/page_beritaujianskripsi.html?${encodedParams}" class="btn btn-outline-primary btn-sm shadow-sm">Buat Berita Acara</a>
                                    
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
                currentContainer.innerHTML = `<div class="alert alert-info">Tidak ada mahasiswa Seminar Akhir Skripsi yang ditugaskan kepada Anda.</div>`;
            } else {
                currentContainer.innerHTML = html;
            }
        }

        // --- 2. RENDER HISTORY UJIAN SKRIPSI ---
        let historyData = [];
        
        rows.forEach(r => {
            const nama = r[2] || ""; // Kolom C
            const nim = r[3] || "";  // Kolom D
            const tglUjian = r[46] || ""; // Kolom AU
            
            const ketuaEmail = (r[97] || "").toLowerCase().trim(); // Kolom CT
            const p1Email = (r[98] || "").toLowerCase().trim();    // Kolom CU
            const p2Email = (r[99] || "").toLowerCase().trim();    // Kolom CV

            let historyRole = "";
            let isDone = false;

            // Jika dia bertugas sebagai examiner AND nilainya sudah masuk (kolom nilai terisi)
            if (ketuaEmail === currentEmail && !!r[48]) { historyRole = "Ketua Sidang"; isDone = true; }
            else if (p1Email === currentEmail && !!r[62]) { historyRole = "Penguji 1"; isDone = true; }
            else if (p2Email === currentEmail && !!r[76]) { historyRole = "Penguji 2"; isDone = true; }

            if (isDone) {
                historyData.push({ nama, nim, tglUjian, role: historyRole });
            }
        });

        // Urutkan History berdasarkan Tanggal Ujian (Terbaru di atas)
        historyData.sort((a, b) => parseIndonesianDate(b.tglUjian) - parseIndonesianDate(a.tglUjian));

        // Inject HTML untuk Collapsible History
        if (!document.getElementById("historySection")) {
            let historyHtml = `
                <div class="mt-5" id="historySection">
                    <button class="btn btn-secondary w-100 d-flex justify-content-between align-items-center shadow-sm" type="button" data-bs-toggle="collapse" data-bs-target="#collapseHistory" aria-expanded="false" aria-controls="collapseHistory">
                        <span class="fw-bold fs-5"><i class="bi bi-clock-history"></i> History Ujian Skripsi</span>
                        <i class="bi bi-chevron-down fw-bold"></i>
                    </button>
                    <div class="collapse mt-3" id="collapseHistory">
                        <div class="card card-body shadow-sm">
                            
                            <!-- Search & Filter Controls -->
                            <div class="row mb-3">
                                <div class="col-md-8 mb-2">
                                    <div class="input-group">
                                        <span class="input-group-text bg-white"><i class="bi bi-search"></i></span>
                                        <input type="text" id="searchHistory" class="form-control" placeholder="Cari NIM, Nama, atau Tanggal Ujian...">
                                    </div>
                                </div>
                                <div class="col-md-4 mb-2">
                                    <select id="filterRoleHistory" class="form-select">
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
                                    <tbody id="historyTableBody">
                                        <!-- Dirender oleh JS -->
                                    </tbody>
                                </table>
                            </div>
                            
                            <!-- Pagination Controls -->
                            <div class="d-flex justify-content-between align-items-center mt-3">
                                <small id="historyPageInfo" class="text-muted"></small>
                                <nav>
                                    <ul class="pagination pagination-sm mb-0" id="historyPagination">
                                        <!-- Dirender oleh JS -->
                                    </ul>
                                </nav>
                            </div>

                        </div>
                    </div>
                </div>
            `;
            
            // Render UI History
            currentContainer.insertAdjacentHTML('afterend', historyHtml);

            // --- LOGIKA FILTER, SEARCH, & PAGINATION ---
            let currentPage = 1;
            const rowsPerPage = 10; // Jumlah baris per halaman

            function renderHistoryTable() {
                const searchQuery = document.getElementById("searchHistory").value.toLowerCase();
                const filterRole = document.getElementById("filterRoleHistory").value;

                // 1. Filter Data
                let filteredData = historyData.filter(h => {
                    const matchSearch = h.nama.toLowerCase().includes(searchQuery) || 
                                        h.nim.toLowerCase().includes(searchQuery) || 
                                        (h.tglUjian || "").toLowerCase().includes(searchQuery);
                    const matchRole = filterRole === "" || h.role === filterRole;
                    return matchSearch && matchRole;
                });

                // 2. Kalkulasi Pagination
                const totalPages = Math.ceil(filteredData.length / rowsPerPage) || 1;
                if (currentPage > totalPages) currentPage = totalPages;
                
                const startIndex = (currentPage - 1) * rowsPerPage;
                const endIndex = startIndex + rowsPerPage;
                const paginatedData = filteredData.slice(startIndex, endIndex);

                // 3. Render Baris Tabel
                const tbody = document.getElementById("historyTableBody");
                if (filteredData.length === 0) {
                    tbody.innerHTML = `<tr><td colspan="6" class="text-center text-muted">Tidak ada data history yang sesuai.</td></tr>`;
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
                                    <button class="btn btn-outline-primary btn-sm" onclick="showCatatanRevisi('${h.nim}', '${h.nama.replace(/'/g, "\\'")}', '${h.tglUjian}')">
                                        <i class="bi bi-file-earmark-text"></i> Lihat Catatan
                                    </button>
                                </td>
                            </tr>
                        `;
                    });
                    tbody.innerHTML = tbodyHtml;
                }

                // 4. Render Pagination UI
                const textAwal = filteredData.length > 0 ? startIndex + 1 : 0;
                const textAkhir = Math.min(endIndex, filteredData.length);
                document.getElementById("historyPageInfo").innerText = `Menampilkan ${textAwal} - ${textAkhir} dari ${filteredData.length} data`;
                
                const paginationUl = document.getElementById("historyPagination");
                let paginationHtml = `
                    <li class="page-item ${currentPage === 1 ? 'disabled' : ''}">
                        <button class="page-link" onclick="changeHistoryPage(${currentPage - 1})">Prev</button>
                    </li>
                `;
                
                for (let i = 1; i <= totalPages; i++) {
                    // Logika untuk mempersingkat tampilan pagination jika halaman > 5
                    if (totalPages > 5) {
                        if (i === 1 || i === totalPages || (i >= currentPage - 1 && i <= currentPage + 1)) {
                            paginationHtml += `<li class="page-item ${i === currentPage ? 'active' : ''}"><button class="page-link" onclick="changeHistoryPage(${i})">${i}</button></li>`;
                        } else if (i === currentPage - 2 || i === currentPage + 2) {
                            paginationHtml += `<li class="page-item disabled"><span class="page-link">...</span></li>`;
                        }
                    } else {
                        paginationHtml += `<li class="page-item ${i === currentPage ? 'active' : ''}"><button class="page-link" onclick="changeHistoryPage(${i})">${i}</button></li>`;
                    }
                }

                paginationHtml += `
                    <li class="page-item ${currentPage === totalPages ? 'disabled' : ''}">
                        <button class="page-link" onclick="changeHistoryPage(${currentPage + 1})">Next</button>
                    </li>
                `;
                paginationUl.innerHTML = paginationHtml;
            }

            // Fungsi global untuk pindah halaman
            window.changeHistoryPage = function(newPage) {
                currentPage = newPage;
                renderHistoryTable();
            };

            // Event Listeners untuk Filter & Search (Reset ke halaman 1 tiap kali mencari)
            document.getElementById("searchHistory").addEventListener("input", () => {
                currentPage = 1;
                renderHistoryTable();
            });
            document.getElementById("filterRoleHistory").addEventListener("change", () => {
                currentPage = 1;
                renderHistoryTable();
            });

            // Render Pertama Kali
            renderHistoryTable();
        }

        // Inject HTML untuk Modal Revisi
        if (!document.getElementById("revisiModal")) {
            const modalHtml = `
            <div class="modal fade" id="revisiModal" tabindex="-1" aria-hidden="true">
                <div class="modal-dialog modal-lg modal-dialog-centered modal-dialog-scrollable">
                    <div class="modal-content">
                        <div class="modal-header bg-primary text-white">
                            <h5 class="modal-title"><i class="bi bi-journal-text me-2"></i>Catatan Revisi Ujian Skripsi</h5>
                            <button type="button" class="btn-close btn-close-white" data-bs-dismiss="modal" aria-label="Close"></button>
                        </div>
                        <div class="modal-body">
                            <div id="revisiLoading" class="text-center py-5">
                                <div class="spinner-border text-primary mb-3" style="width: 3rem; height: 3rem;" role="status"></div>
                                <h6 class="text-muted">Memuat catatan dari database...</h6>
                            </div>
                            <div id="revisiContent" style="display:none;">
                                <table class="table table-borderless table-sm mb-4 w-auto">
                                    <tr><td class="fw-bold text-muted">Nama</td><td>:</td><td id="revisiModalNama" class="fw-bold"></td></tr>
                                    <tr><td class="fw-bold text-muted">NIM</td><td>:</td><td id="revisiModalNim"></td></tr>
                                    <tr><td class="fw-bold text-muted">Tanggal Ujian</td><td>:</td><td id="revisiModalTgl"></td></tr>
                                </table>

                                <h6 class="fw-bold text-primary border-bottom border-2 border-primary pb-2 mb-3 mt-4">Rekapitulasi Nilai Skripsi</h6>
                                <div class="table-responsive mb-4">
                                    <table class="table table-bordered text-center align-middle mb-0">
                                        <thead class="table-light">
                                            <tr>
                                                <th>Nilai Proposal (1)</th>
                                                <th>Nilai Seminar Akhir (3)</th>
                                                <th>Nilai Akhir</th>
                                                <th>Huruf</th>
                                            </tr>
                                        </thead>
                                        <tbody>
                                            <tr>
                                                <td id="revNilaiProp">-</td>
                                                <td id="revNilaiSem">-</td>
                                                <td id="revNilaiAkhir" class="fw-bold text-primary fs-5">-</td>
                                                <td id="revNilaiHuruf" class="fw-bold text-success fs-5">-</td>
                                            </tr>
                                        </tbody>
                                    </table>
                                </div>
                                <h6 class="fw-bold text-primary border-bottom border-2 border-primary pb-2 mb-3">Detail Catatan</h6>
                                
                                <div class="mb-3">
                                    <span class="fw-bold text-secondary d-block mb-1">Catatan Revisi Judul:</span>
                                    <div class="p-3 bg-light border rounded text-dark" id="revJudul"></div>
                                </div>
                                <div class="mb-3">
                                    <span class="fw-bold text-secondary d-block mb-1">Catatan Revisi Metode Penulisan:</span>
                                    <div class="p-3 bg-light border rounded text-dark" id="revMetode"></div>
                                </div>
                                <div class="mb-3">
                                    <span class="fw-bold text-secondary d-block mb-1">Catatan Revisi Teknik Penulisan:</span>
                                    <div class="p-3 bg-light border rounded text-dark" id="revTeknik"></div>
                                </div>
                                <div class="mb-3">
                                    <span class="fw-bold text-secondary d-block mb-1">Saran-Saran Lain:</span>
                                    <div class="p-3 bg-light border rounded text-dark" id="revSaran"></div>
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
        console.error("Error loading ujian skripsi data:", err);
        const errContainer = document.getElementById("ujianSkripsiList");
        if (errContainer) {
            errContainer.innerHTML = `<div class="alert alert-danger">Gagal memuat data ujian skripsi.</div>`;
        }
    }
}

// Fungsi global untuk membuka Modal Catatan Revisi dan fetch datanya
window.showCatatanRevisi = async function(nim, nama, tgl) {
    // Tampilkan modal dan set state loading
    const modal = new bootstrap.Modal(document.getElementById('revisiModal'));
    document.getElementById('revisiModalNama').textContent = nama;
    document.getElementById('revisiModalNim').textContent = nim;
    document.getElementById('revisiModalTgl').textContent = tgl || "-";
    
    document.getElementById('revisiContent').style.display = 'none';
    document.getElementById('revisiLoading').style.display = 'block';
    modal.show();

    const masterRow = globalMasterSkripsiRows.find(r => r[3] && r[3].toString().trim() === nim.trim());
    if (masterRow) {
        const nilaiProposal = parseFloat(masterRow[44]) || 0; // Kolom AS
        const nilaiSeminar = parseFloat(masterRow[89]) || 0;  // Kolom CL
        const nilaiAkhir = ((nilaiProposal + 3 * nilaiSeminar) / 4).toFixed(2);
        
        let nilaiHuruf = "E";
        if (nilaiAkhir >= 80) nilaiHuruf = "A";
        else if (nilaiAkhir >= 77.5) nilaiHuruf = "A-";
        else if (nilaiAkhir >= 75) nilaiHuruf = "A/B";
        else if (nilaiAkhir >= 72.5) nilaiHuruf = "B+";
        else if (nilaiAkhir >= 70) nilaiHuruf = "B";
        else if (nilaiAkhir >= 67.5) nilaiHuruf = "B-";
        else if (nilaiAkhir >= 65) nilaiHuruf = "B/C";
        else if (nilaiAkhir >= 62.5) nilaiHuruf = "C+";
        else if (nilaiAkhir >= 60) nilaiHuruf = "C";
        else if (nilaiAkhir >= 57.5) nilaiHuruf = "C-";
        else if (nilaiAkhir >= 55) nilaiHuruf = "C/D";
        else if (nilaiAkhir >= 52.5) nilaiHuruf = "D+";
        else if (nilaiAkhir >= 50) nilaiHuruf = "D";

        document.getElementById('revNilaiProp').textContent = nilaiProposal;
        document.getElementById('revNilaiSem').textContent = nilaiSeminar;
        document.getElementById('revNilaiAkhir').textContent = nilaiAkhir;
        document.getElementById('revNilaiHuruf').textContent = nilaiHuruf;
    } else {
        document.getElementById('revNilaiProp').textContent = "-";
        document.getElementById('revNilaiSem').textContent = "-";
        document.getElementById('revNilaiAkhir').textContent = "-";
        document.getElementById('revNilaiHuruf').textContent = "-";
    }

    const REV_SHEET_ID = "1YmGde6WQRMDZWPEsB70k18bYdfBBCwOSoo8dTw54mRg";
    const API_KEY = "AIzaSyAIMaIBK9yuZFAqkMyx9cOl_o21ohWi588"; 
    const url = `https://sheets.googleapis.com/v4/spreadsheets/${REV_SHEET_ID}/values/Sheet1?key=${API_KEY}`;

    try {
        const res = await fetch(url);
        const data = await res.json();
        const rows = data.values?.slice(2) || []; // Melewati 2 baris header

        // Cari berdasarkan NIM di kolom C (index 2)
        const row = rows.find(r => r[2] && r[2].toString().trim() === nim.trim());

        if (row) {
            document.getElementById('revJudul').innerHTML = (row[10] || "<em>- Tidak ada catatan -</em>").replace(/\n/g, '<br>');
            document.getElementById('revMetode').innerHTML = (row[11] || "<em>- Tidak ada catatan -</em>").replace(/\n/g, '<br>');
            document.getElementById('revTeknik').innerHTML = (row[12] || "<em>- Tidak ada catatan -</em>").replace(/\n/g, '<br>');
            document.getElementById('revSaran').innerHTML = (row[13] || "<em>- Tidak ada catatan -</em>").replace(/\n/g, '<br>');
        } else {
            const emptyText = "<em>Data revisi untuk mahasiswa ini belum diisi atau tidak ditemukan.</em>";
            document.getElementById('revJudul').innerHTML = emptyText;
            document.getElementById('revMetode').innerHTML = emptyText;
            document.getElementById('revTeknik').innerHTML = emptyText;
            document.getElementById('revSaran').innerHTML = emptyText;
        }
    } catch (err) {
        console.error("Gagal menarik catatan revisi:", err);
        document.getElementById('revJudul').innerHTML = "<span class='text-danger'>Gagal memuat data karena error jaringan.</span>";
        document.getElementById('revMetode').innerHTML = "-";
        document.getElementById('revTeknik').innerHTML = "-";
        document.getElementById('revSaran').innerHTML = "-";
    } finally {
        // Hilangkan loading dan munculkan konten
        document.getElementById('revisiLoading').style.display = 'none';
        document.getElementById('revisiContent').style.display = 'block';
    }
}