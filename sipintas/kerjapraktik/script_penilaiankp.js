// --- Ambil mahasiswa dari query string ---
function getMahasiswaFromQuery() {
    const params = new URLSearchParams(window.location.search);
    const kelompok = params.get("kelompok") || "";

    let result = [];
    let index = 1;
    while (params.get("nama" + index) && params.get("nim" + index)) {
        result.push({
            no: index,
            nama: params.get("nama" + index),
            nim: params.get("nim" + index),
            studentID: params.get("niu" + index),
            kelompok: kelompok
        });
        index++;
    }
    return result;
}

function getKelompokInfoFromQuery() {
    const params = new URLSearchParams(window.location.search);

    return {
        kelompok: params.get("kelompok") || "",
        pembimbing: params.get("pembimbing") || "",
        topikusulan: params.get("topikusulan") || "",
        instansiKP: params.get("instansiKP") || "",
        linkGDriveProposalKP: params.get("linkGDriveProposalKP") || "",
        linkGDriveLapAkhirKP: params.get("linkGDriveLapAkhirKP") || "",
        linkGDrivePosterKP: params.get("linkGDrivePosterKP") || "",
    };
}

async function fetchPhotoURL(studentID) {
    const GAS_URL = "https://script.google.com/macros/s/AKfycbx04fxpy-KNCmvxtGwYqJTfDNuPDmaZGPIsIm57Z_JFE5Tsm1JDGsvg1KzKSi4NgXYcRQ/exec";
    try {
        const res = await fetch(
            `${GAS_URL}?action=getPhoto&studentID=${encodeURIComponent(studentID)}`
        );
        const data = await res.json();
        
        // CHANGE THIS LINE: use data.image_data instead of data.url
        return data.status === "ok" ? data.image_data : null;
        
    } catch (err) {
        console.warn("Photo fetch failed:", studentID, err);
        return null;
    }
}

document.addEventListener("DOMContentLoaded", async () => {
    const dataMahasiswa = getMahasiswaFromQuery(); 

    // DOM refs dasar
    const tbody = document.getElementById("tabelMahasiswa");

    // -------------- build mahasiswa list (tabel paling atas) ----------------
    tbody.innerHTML = "";

    const photoPromises = dataMahasiswa.map(async (m) => {
        if (m.studentID) {
            try {
                const url = await fetchPhotoURL(m.studentID);
                if (url) return `<img src="${url}" style="width:60px;height:80px;object-fit:cover;border-radius:4px">`;
                return '<img src="../assets/default.jpeg" style="width:60px;height:60px;object-fit:cover;border-radius:4px">';
            } catch (err) {
                console.error("Photo fetch error for", m.studentID, err);
                return "Error";
            }
        }
        return "—";
    });

    const photos = await Promise.all(photoPromises);

    dataMahasiswa.forEach((m, idx) => {
        const tr = document.createElement("tr");
        tr.innerHTML = `
            <td>${m.no}</td>
            <td>${m.nama}</td>
            <td>${m.nim}</td>
            <td>${photos[idx]}</td>
            <td><input type="text" class="form-control input-keterangan" placeholder="Pindah kelompok, dll..." style="width:100%; min-width:150px;"></td>
        `;
        tbody.appendChild(tr);
    });

    // -------------- populate kelompok info ---------------- 
    const kelompokInfo = getKelompokInfoFromQuery();

    document.getElementById("kelompok").textContent = kelompokInfo.kelompok;
    document.getElementById("pembimbing").textContent = kelompokInfo.pembimbing;
    document.getElementById("judulUsulanTopikKP").textContent = kelompokInfo.topikusulan;
    
    // // Pastikan ID instansiKP ada di HTML
    // const instansiEl = document.getElementById("instansiKP");
    // if(instansiEl) instansiEl.textContent = kelompokInfo.instansiKP;
    // --- SETUP INSTANSI KP BESERTA FITUR EDIT ---
    const instansiText = document.getElementById("instansiKPText");
    const instansiInput = document.getElementById("instansiKPInput");
    const btnEditInstansi = document.getElementById("btnEditInstansi");
    const btnSaveInstansi = document.getElementById("btnSaveInstansi");
    const instansiSpinner = document.getElementById("instansiSpinner");

    if (instansiText) instansiText.textContent = kelompokInfo.instansiKP;

    if (btnEditInstansi && btnSaveInstansi) {
        // Klik tombol pensil
        btnEditInstansi.addEventListener("click", () => {
            instansiInput.value = instansiText.textContent;
            instansiText.classList.add("d-none");
            btnEditInstansi.classList.add("d-none");
            instansiInput.classList.remove("d-none");
            btnSaveInstansi.classList.remove("d-none");
            instansiInput.focus();
        });

        // Fungsi batal edit
        function cancelEditInstansi() {
            instansiInput.classList.add("d-none");
            btnSaveInstansi.classList.add("d-none");
            instansiText.classList.remove("d-none");
            btnEditInstansi.classList.remove("d-none");
        }

        // Klik tombol save (floppy disk)
        btnSaveInstansi.addEventListener("click", () => {
            const newValue = instansiInput.value.trim();
            
            if (newValue === instansiText.textContent) {
                cancelEditInstansi(); // Batal jika tidak ada perubahan
                return;
            }

            instansiSpinner.classList.remove("d-none");
            btnSaveInstansi.disabled = true;
            instansiInput.disabled = true;

            // Kumpulkan semua NIM dari anggota kelompok
            const nims = dataMahasiswa.map(m => m.nim);

            const payload = {
                action: "updateInstansi",
                nims: nims,
                instansiBaru: newValue
            };

            const formBody = new URLSearchParams();
            formBody.append("data", JSON.stringify(payload));

            // URL POST Penilaian KP Anda
            fetch("https://script.google.com/macros/s/AKfycbyTVzgnxzU4zCYUf8zXfHmohSiQsBchz4SLS7Ru25VuPzE9wsRUeW1jBkYVqKoIbqH7/exec", {
                method: "POST",
                body: formBody
            })
            .then(res => res.json())
            .then(result => {
                if (result.status === "success") {
                    instansiText.textContent = newValue;
                    Swal.fire({
                        icon: 'success',
                        title: 'Tersimpan!',
                        text: 'Instansi KP berhasil diperbarui untuk seluruh anggota kelompok.',
                        timer: 2000,
                        showConfirmButton: false
                    });
                } else {
                    Swal.fire('Error', 'Gagal memperbarui Instansi KP: ' + result.message, 'error');
                }
            })
            .catch(err => {
                console.error(err);
                Swal.fire('Error', 'Terjadi kesalahan jaringan.', 'error');
            })
            .finally(() => {
                instansiSpinner.classList.add("d-none");
                btnSaveInstansi.disabled = false;
                instansiInput.disabled = false;
                cancelEditInstansi();
            });
        });
    }
    // --- AKHIR FITUR EDIT INSTANSI ---

    setLink("linkGoogleDriveProposalKP", kelompokInfo.linkGDriveProposalKP);
    setLink("linkGoogleDriveLaporanAkhirKP", kelompokInfo.linkGDriveLapAkhirKP);
    setLink("linkGoogleDrivePosterKP", kelompokInfo.linkGDrivePosterKP);

    // --- FUNGSI HELPER UNTUK SETUP KEDUA TABEL PENILAIAN ---
    function setupTabelPenilaian(tbodyId, rowRerataId, rowNilaiHurufId, headerRowId, mergedHeaderId) {
        const rubrikRows = document.querySelectorAll(`#${tbodyId} tr`);
        const rowRerata = document.getElementById(rowRerataId);
        const rowNilaiHuruf = document.getElementById(rowNilaiHurufId);
        const headerRow = document.getElementById(headerRowId);
        const mergedHeader = document.getElementById(mergedHeaderId);

        // A. Merge kolom "Penilaian Mahasiswa"
        if(mergedHeader) {
            mergedHeader.colSpan = dataMahasiswa.length;
        }

        // B. Inject Header "Mhs-1", "Mhs-2" dll
        if(headerRow) {
            dataMahasiswa.forEach((m, idx) => {
                const th = document.createElement("th");
                th.textContent = `Mhs-${idx + 1}`;
                th.style.width = "80px";
                th.className = "text-center align-middle";
                headerRow.appendChild(th);
            });
        }

        // C. Inject input scores ke tiap baris rubrik
        rubrikRows.forEach(row => {
            // Beri class col-kategori ke sel kategori (kolom index 3,4,5,6) 
            for (let c = 2; c < 6; c++) { 
                if(row.cells[c]) row.cells[c].classList.add("col-kategori");
            }

            dataMahasiswa.forEach(() => {
                const td = document.createElement("td");
                // Class untuk meratakan form ke tengah kotak
                td.className = "align-middle text-center"; 
                td.innerHTML = `<input type="number" min="0" max="100" class="form-control text-center score-input mx-auto" style="width:80px">`;
                row.appendChild(td);
            });
        });

        // D. Setup Rerata & Nilai Huruf
        Array.from(rowRerata.children).forEach(ch => {
            if (!ch.id || !ch.id.includes("Label")) ch.remove();
        });
        dataMahasiswa.forEach(() => {
            const td = document.createElement("td");
            td.className = "align-middle text-center";
            td.innerHTML = `<input type="text" class="form-control text-center fw-bold bg-light rerata-col mx-auto" readonly style="width:80px">`;
            rowRerata.appendChild(td);
        });

        Array.from(rowNilaiHuruf.children).forEach(ch => {
            if (!ch.id || !ch.id.includes("Label")) ch.remove();
        });
        dataMahasiswa.forEach(() => {
            const td = document.createElement("td");
            td.className = "align-middle text-center";
            td.innerHTML = `<input type="text" class="form-control text-center fw-bold bg-light nilai-huruf-col mx-auto" readonly style="width:80px">`;
            rowNilaiHuruf.appendChild(td);
        });
    }

    // Eksekusi setup untuk Tabel 1 (Dosen)
    setupTabelPenilaian("tabelPenilaian", "rowRerata", "rowNilaiHuruf", "headerMahasiswa", "penilaianMahasiswaHeader");
    
    // Eksekusi setup untuk Tabel 2 (Instansi)
    setupTabelPenilaian("tabelPenilaianInstansi", "rowRerataInstansi", "rowNilaiHurufInstansi", "headerMahasiswaInstansi", "penilaianMahasiswaHeaderInstansi");


    // --- FUNGSI HITUNG RERATA (Tetap Sama) ---
    function hitungRerataUntukTabel(tbodyId, rowRerataId, rowNilaiHurufId) {
        const rows = document.querySelectorAll(`#${tbodyId} tr`);
        const rerataInputs = document.querySelectorAll(`#${rowRerataId} .rerata-col`);
        const nilaiHurufInputs = document.querySelectorAll(`#${rowNilaiHurufId} .nilai-huruf-col`);

        rerataInputs.forEach((input, colIdx) => {
            let total = 0;
            let count = 0;

            rows.forEach(row => {
                const inputs = row.querySelectorAll(".score-input"); 
                if (inputs[colIdx] && inputs[colIdx].value !== "") {
                    total += parseFloat(inputs[colIdx].value) || 0;
                    count++;
                }
            });

            if (count > 0) {
                const avg = total / count;
                input.value = avg.toFixed(2);
                if (nilaiHurufInputs[colIdx]) {
                    nilaiHurufInputs[colIdx].value = konversiNilaiHuruf(avg);
                }
            } else {
                input.value = "";
                if (nilaiHurufInputs[colIdx]) nilaiHurufInputs[colIdx].value = "";
            }
        });
    }

    // Listener Input
    document.querySelectorAll(".score-input").forEach(inp => {
        inp.addEventListener("input", (e) => {
            const tbody = e.target.closest("tbody").id;
            if (tbody === "tabelPenilaian") {
                hitungRerataUntukTabel("tabelPenilaian", "rowRerata", "rowNilaiHuruf");
            } else if (tbody === "tabelPenilaianInstansi") {
                hitungRerataUntukTabel("tabelPenilaianInstansi", "rowRerataInstansi", "rowNilaiHurufInstansi");
            }
        });
    });


    // -------------- TOGGLE KATEGORI UNTUK KEDUA TABEL --------------
    let kategoriVisible = true;

    function updateRerataColspan() {
        let baseCols = 2; 
        if (kategoriVisible) baseCols += 4;
        
        // Update colspan di semua label footer
        ["rerataLabel", "nilaiHurufLabel", "rerataLabelInstansi", "nilaiHurufLabelInstansi"].forEach(id => {
            const el = document.getElementById(id);
            if(el) el.colSpan = baseCols;
        });
    }
    updateRerataColspan();

    // Ambil SEMUA tombol toggle (berdasarkan id yang mengandung kata toggleKategori)
    const toggleBtns = document.querySelectorAll("[id^='toggleKategori']");
    
    toggleBtns.forEach(btn => {
        btn.addEventListener("click", () => {
            kategoriVisible = !kategoriVisible;

            // Toggle merged header di kedua tabel
            const katH1 = document.getElementById("kategoriHeader");
            const katH2 = document.getElementById("kategoriHeaderInstansi");
            if(katH1) katH1.style.display = kategoriVisible ? "" : "none";
            if(katH2) katH2.style.display = kategoriVisible ? "" : "none";

            // Toggle semua cell kategori di kedua tabel
            document.querySelectorAll(".col-kategori").forEach(el => {
                el.style.display = kategoriVisible ? "" : "none";
            });

            updateRerataColspan();

            // Ubah teks di semua tombol toggle secara bersamaan
            toggleBtns.forEach(b => {
                b.textContent = kategoriVisible ? "▼ Sembunyikan Kategori" : "▶ Tampilkan Kategori";
            });
        });
    });

    // --- Autocomplete Dosen ---
    const dosenInput = document.getElementById("dosenPenguji");

    // --- Ambil data dosen dari autentikasi ---
    const user = JSON.parse(sessionStorage.getItem("user"));

    if (!user) {
        alert("Sesi login tidak ditemukan. Silakan login ulang.");
        window.location.href = "../login.html";
        return;
    }

    // Set nama dosen otomatis
    dosenInput.value = user.nama || user.name || "";

    // Set role otomatis
    const roleSelect = document.getElementById("role");
    const params = new URLSearchParams(window.location.search);
    const role = params.get("role");

    if (!role) {
        alert("Role tidak ditemukan. Akses tidak valid.");
        window.location.href = "../index.html";
        return;
    }
    roleSelect.value = role;
    roleSelect.disabled = true;    

    // --- Kirim data ke Google Apps Script ---
    const loadingOverlay = document.getElementById("loadingOverlay");

    document.getElementById("btnKirim").addEventListener("click", async () => {
        const role = document.getElementById("role").value;
        const namaDosen = document.getElementById("dosenPenguji").value.trim();

        if (!namaDosen) {
            Swal.fire({
                icon: 'warning',
                title: 'Nama Dosen Kosong',
                text: 'Silakan isi nama dosen penguji terlebih dahulu.'
            });
            return;
        }

        Swal.fire({
            title: "Kirim Nilai Sekarang?",
            text: "Pastikan semua nilai yang Anda masukkan sudah benar.",
            icon: "question",
            showCancelButton: true,
            confirmButtonColor: "#3085d6",
            cancelButtonColor: "#d33",
            confirmButtonText: "Ya, Kirim!",
            cancelButtonText: "Batal"
        }).then((result) => {
            // Jika user menekan tombol "Ya, Kirim!"
            if (result.isConfirmed) {
                jalankanKirimData(role, namaDosen);
            }
        });
    });

    function jalankanKirimData(role, namaDosen) {
        const loadingText = document.getElementById("loadingText");
        if (loadingText) loadingText.innerText = "Mengirim data ke sistem...";

        loadingOverlay.style.display = "flex";

        const scores = [];
        const rows = document.querySelectorAll("tbody.rubrik-penilaian tr");
        rows.forEach(row => {
            const inputs = row.querySelectorAll(".score-input");
            scores.push(Array.from(inputs).map(inp => parseFloat(inp.value) || 0));
        });

        const judulRealisasiEl = document.getElementById("inputJudulRealisasi");
        const judulRealisasi = judulRealisasiEl ? judulRealisasiEl.value.trim() : "";

        const tglMulaiEl = document.getElementById("tglMulaiKP");
        const tglSelesaiEl = document.getElementById("tglSelesaiKP");
        const tglMulai = tglMulaiEl ? tglMulaiEl.value : "";
        const tglSelesai = tglSelesaiEl ? tglSelesaiEl.value : "";
       
        const keteranganInputs = document.querySelectorAll(".input-keterangan");
        const mahasiswaLengkap = dataMahasiswa.map((m, idx) => {
            return {
                ...m,
                keterangan: keteranganInputs[idx] ? keteranganInputs[idx].value.trim() : ""
            };
        });

        const data = {
            namaDosen: namaDosen,
            mahasiswa: mahasiswaLengkap,
            role: role,
            scores: scores,
            tanggal: getTanggalIndonesia(),
            judulRealisasi: judulRealisasi,
            tglMulai: tglMulai,
            tglSelesai: tglSelesai
        };

        const formBody = new URLSearchParams();
        formBody.append("data", JSON.stringify(data));

        fetch("https://script.google.com/macros/s/AKfycbyTVzgnxzU4zCYUf8zXfHmohSiQsBchz4SLS7Ru25VuPzE9wsRUeW1jBkYVqKoIbqH7/exec", {
            method: "POST",
            body: formBody
        })
            .then(res => res.json())
            .then(result => {
                if (result.status === "success") {
                      Swal.fire({
                        icon: 'success',
                        title: 'Nilai Berhasil Dikirim!',
                        html: 'Silakan kembali ke <strong>Dashboard</strong> dan lakukan penilaian ke kelompok berikutnya.',
                    });
                } else {
                      Swal.fire({
                        icon: 'error',
                        title: 'Gagal Mengirim Nilai',
                        text: result.message || "Terjadi kesalahan pada sistem."
                    });
                }
            })
            .catch(err => {
                console.error("Error:", err);
                Swal.fire("Error", "Terjadi kesalahan saat mengirim data.", "error");
            })
            .finally(() => {
                loadingOverlay.style.display = "none";
            });
    }

    // --- KIRIM DATA INSTANSI KP ---
    const btnKirimInstansi = document.getElementById("btnKirimInstansi");
    if (btnKirimInstansi) {
        btnKirimInstansi.addEventListener("click", () => {
            const namaPembimbingInstansi = document.getElementById("inputPembimbingInstansi").value.trim();

            if (!namaPembimbingInstansi) {
                Swal.fire('Peringatan', 'Nama Pembimbing Instansi belum diisi.', 'warning');
                return;
            }

            Swal.fire({
                title: "Kirim Nilai Instansi KP?",
                icon: "question",
                showCancelButton: true,
                confirmButtonText: "Ya, Kirim!"
            }).then((result) => {
                if (result.isConfirmed) {
                    jalankanKirimDataInstansi(namaPembimbingInstansi);
                }
            });
        });
    }

    function jalankanKirimDataInstansi(namaPembimbingInstansi) {
        loadingOverlay.style.display = "flex";

        const scoresInstansi = [];
        const rowsInstansi = document.querySelectorAll("#tabelPenilaianInstansi tr");
        rowsInstansi.forEach(row => {
            const inputs = row.querySelectorAll(".score-input");
            scoresInstansi.push(Array.from(inputs).map(inp => parseFloat(inp.value) || 0));
        });

        // AMBIL LINK BUKTI DOKUMEN
        const linkBuktiEl = document.getElementById("linkBuktiPenilaianInstansi");
        const linkBukti = linkBuktiEl ? linkBuktiEl.value.trim() : "";

        // Ingat, kita tidak perlu mengirim judulRealisasi atau keterangan lagi
        const data = {
            namaPembimbingInstansi: namaPembimbingInstansi,
            mahasiswa: dataMahasiswa, 
            scores: scoresInstansi,
            tanggal: getTanggalIndonesia(),
            linkBukti: linkBukti
        };

        const formBody = new URLSearchParams();
        formBody.append("data", JSON.stringify(data));

        fetch("https://script.google.com/macros/s/AKfycbxBD7BuocEoV5dGU3fYNou9qJiFWYvJWI3OKx71SuDFTF98ZAcXcDXPGxBJHPC7aYi5pA/exec", { 
            method: "POST",
            body: formBody
        })
        .then(res => res.json())
        .then(result => {
             if (result.status === "success") {
                 Swal.fire('Berhasil', 'Nilai Instansi berhasil dikirim!', 'success');
             } else {
                 Swal.fire('Gagal', result.message, 'error');
             }
        })
        .catch(err => Swal.fire('Error', 'Gagal mengirim data instansi.', 'error'))
        .finally(() => loadingOverlay.style.display = "none");
    }

    // --- Helper: Tanggal Indonesia ---
    function getTanggalIndonesia() {
        const bulan = [
            "Januari", "Februari", "Maret", "April", "Mei", "Juni",
            "Juli", "Agustus", "September", "Oktober", "November", "Desember"
        ];
        const today = new Date();
        return `${today.getDate()} ${bulan[today.getMonth()]} ${today.getFullYear()}`;
    }

    
    function showModal({ type, title, message }) {
        const modal = document.getElementById("notifyModal");
        const icon = document.getElementById("modalIcon");
        const titleEl = document.getElementById("modalTitle");
        const msgEl = document.getElementById("modalMessage");

        // Reset
        icon.className = "modal-icon";
        icon.textContent = "";

        if (type === "success") {
            icon.textContent = "✔";
            icon.classList.add("success");
        } else if (type === "error") {
            icon.textContent = "✖";
            icon.classList.add("error");
        }

        titleEl.textContent = title;
        msgEl.innerHTML = message.replace(/\n/g, "<br>");

        modal.classList.remove("hidden");
        }

        // Close modal
        document.getElementById("btnModalOk").addEventListener("click", () => {
        document.getElementById("notifyModal").classList.add("hidden");
        });

        // Redirect
        document.getElementById("btnModalDashboard").addEventListener("click", () => {
        window.location.href = "../index.html?page=kerjapraktik";
        });

    function konversiNilaiHuruf(rerata) {
        if (rerata >= 80) return "A";
        if (rerata >= 77.5) return "A-";
        if (rerata >= 75) return "A/B";
        if (rerata >= 72.5) return "B+";
        if (rerata >= 70) return "B";
        if (rerata >= 67.5) return "B-";
        if (rerata >= 65) return "B/C";
        if (rerata >= 62.5) return "C+";
        if (rerata >= 60) return "C";
        if (rerata >= 57.5) return "C-";
        if (rerata >= 55) return "C/D";
        if (rerata >= 52.5) return "D+";
        if (rerata >= 50) return "D";
        return "E";
        }

    function setLink(elementId, url) {
        const el = document.getElementById(elementId);
        if (!el) return;

        if (url) {
            el.innerHTML = `<a href="${url}" target="_blank" rel="noopener noreferrer">${url}</a>`;
        } else {
            el.textContent = "-";
        }
    }

    // =========================================================================
    // FITUR LOAD NILAI (GEODESI & INSTANSI)
    // =========================================================================

    // GANTI STRING INI DENGAN URL DEPLOY GAS 'doGet' YANG BARU DIBUAT TADI
    const GAS_LOAD_URL = "https://script.google.com/macros/s/AKfycbxRxzRGOzMyG2MiG0AloEHSrxVIAAHNeH1BtDDouIurR49vUdRuUBCkP-QS5eCzfkctOQ/exec"; 

    async function jalankanLoadNilai(tipe, btnId, tbodyId, rowRerataId, rowNilaiHurufId) {
        const btn = document.getElementById(btnId);
        const originalText = btn.innerHTML;
        
        // Ubah state tombol saat loading
        btn.innerHTML = `<span class="spinner-border spinner-border-sm" role="status" aria-hidden="true"></span> Loading...`;
        btn.disabled = true;

        try {
            // Gabungkan semua NIM mahasiswa menjadi satu string dipisah koma
            const nims = dataMahasiswa.map(m => m.nim).join(",");
            const url = `${GAS_LOAD_URL}?type=${tipe}&nims=${encodeURIComponent(nims)}`;
            
            const res = await fetch(url);
            const result = await res.json();

            if (result.status === "success") {
                const fetchedData = result.data;
                const rows = document.querySelectorAll(`#${tbodyId} tr`);
                
                let dataFound = false;

                // Loop tiap mahasiswa berdasarkan posisinya di kolom tabel
                dataMahasiswa.forEach((m, colIdx) => {
                    const nim = m.nim.trim();
                    const scoresMhs = fetchedData[nim]; // Array nilai [q1, q2, q3, ...]

                    if (scoresMhs && scoresMhs.length > 0) {
                        // Cek apakah ada minimal 1 nilai yang tidak kosong untuk memvalidasi data ada
                        if (scoresMhs.some(s => s !== "")) dataFound = true;

                        // Loop tiap baris CPMK pada tabel
                        rows.forEach((row, rowIdx) => {
                            const inputs = row.querySelectorAll(".score-input");
                            // Jika ada kolom input untuk mahasiswa ini dan ada data nilainya
                            if (inputs[colIdx] && scoresMhs[rowIdx] !== undefined) {
                                inputs[colIdx].value = scoresMhs[rowIdx];
                            }
                        });
                    }
                });

                if (dataFound) {
                    // Kalkulasi ulang rerata & nilai huruf secara otomatis setelah nilai dimasukkan
                    hitungRerataUntukTabel(tbodyId, rowRerataId, rowNilaiHurufId);
                    
                    Swal.fire({
                        icon: 'success',
                        title: 'Nilai Berhasil Dimuat',
                        text: `Data nilai ${tipe === 'geodesi' ? 'Dosen' : 'Instansi'} telah ditarik dari database.`,
                        timer: 2000,
                        showConfirmButton: false
                    });
                } else {
                    Swal.fire('Info', `Belum ada data nilai ${tipe === 'geodesi' ? 'Dosen' : 'Instansi'} yang tersimpan untuk kelompok ini.`, 'info');
                }

            } else {
                Swal.fire('Gagal', result.message || 'Gagal memuat data.', 'error');
            }
        } catch (err) {
            console.error(err);
            Swal.fire('Error', 'Terjadi kesalahan jaringan saat menarik data.', 'error');
        } finally {
            // Kembalikan state tombol
            btn.innerHTML = originalText;
            btn.disabled = false;
        }
    }

    // Attach Event Listener ke Tombol Load Geodesi
    const btnLoadNilai = document.getElementById("btnLoadNilai");
    if (btnLoadNilai) {
        btnLoadNilai.addEventListener("click", () => {
            jalankanLoadNilai("geodesi", "btnLoadNilai", "tabelPenilaian", "rowRerata", "rowNilaiHuruf");
        });
    }

    // Attach Event Listener ke Tombol Load Instansi
    const btnLoadNilaiInstansi = document.getElementById("btnLoadNilaiInstansi");
    if (btnLoadNilaiInstansi) {
        btnLoadNilaiInstansi.addEventListener("click", () => {
            jalankanLoadNilai("instansi", "btnLoadNilaiInstansi", "tabelPenilaianInstansi", "rowRerataInstansi", "rowNilaiHurufInstansi");
        });
    }
});    