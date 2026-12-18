const REKAPTESIS_ADMIN_EMAILS = [
    "afiat@ugm.ac.id",
    "helmy@ugm.ac.id",
    "calvin.wijaya@mail.ugm.ac.id",
    "cecep.pratama@ugm.ac.id",
    "herisutanta@ugm.ac.id",
    "madeandi@ugm.ac.id"
];

async function loadRekapTesisData() {  
    const user = JSON.parse(sessionStorage.getItem("user"));
    const currentEmail = user.email.toLowerCase().trim();
    const isAdmin = REKAPTESIS_ADMIN_EMAILS.includes(currentEmail);

    const SHEET_ID = "1lg2tfyzMX99Ib-b5gZ31dGnHHqLHDpElQO22VMVaPbs";
    const API_KEY = "AIzaSyAIMaIBK9yuZFAqkMyx9cOl_o21ohWi588";
    const url = `https://sheets.googleapis.com/v4/spreadsheets/${SHEET_ID}/values/Sheet1?key=${API_KEY}`;

    try {
        const res = await fetch(url);
        const data = await res.json();
        const rows = data.values?.slice(1) || [];
        const validStatuses = ["selesai", "sidang akhir"];
        
        const COL_KETUA   = 136;
        const COL_PENGUJI1 = 137;
        const COL_PENGUJI2 = 138;

        const rekaptesisRows = rows.filter(r => {
            const status = r[0]?.trim().toLowerCase();
            if (!validStatuses.includes(status)) return false;
            if (isAdmin) return true;
            const ketua = (r[COL_KETUA] || "").toLowerCase();
            if (ketua === currentEmail) return true;
            return false;
        });

        let userRole = null;

        // PRIORITAS 1: Admin selalu menang
        if (isAdmin) {
            userRole = "admin";
        } else {
            // PRIORITAS 2 & 3: Hanya cek Ketua/Penguji jika dia bukan Admin
            for (const r of rekaptesisRows) {
                const ketua = (r[COL_KETUA] || "").toLowerCase();
                const penguji1 = (r[COL_PENGUJI1] || "").toLowerCase();
                const penguji2 = (r[COL_PENGUJI2] || "").toLowerCase();

                if (ketua === currentEmail) {
                    userRole = "ketuaSidang";
                    break;
                }
                if (penguji1 === currentEmail || penguji2 === currentEmail) {
                    userRole = "penguji";
                    // Jangan dibreak, karena siapa tahu di baris berikutnya dia ketua sidang
                }
            }
        }

        // Validasi akses penguji
        if (userRole === "penguji") {
            document.getElementById("rekaptesisList").innerHTML = `
                <div class="alert alert-warning">
                    Anda terdaftar sebagai <strong>Penguji</strong>.
                    Menu rekapitulasi nilai hanya dapat diakses oleh
                    <strong>Ketua Sidang</strong> atau <strong>Administrator</strong>.
                </div>
            `;
            return;
        }

        // Validasi akses umum
        if (userRole !== "ketuaSidang" && userRole !== "admin") {
            document.getElementById("rekaptesisList").innerHTML = `
                <div class="alert alert-info">
                    Anda tidak memiliki hak akses ke menu ini. (Hanya untuk Admin dan Ketua Sidang)
                </div>
            `;
            return;
        }        

        // Jika tidak ada data mahasiswa
        if (rekaptesisRows.length === 0) {
            document.getElementById("rekaptesisList").innerHTML =
                `<div class="alert alert-info">Belum ada mahasiswa yang selesai ujian Tesis.</div>`;
            return;
        }

        // Buka tag tabel Bootstrap
        let html = `
            <div class="table-responsive">
                <table class="table table-bordered table-striped align-middle table-hover">
                    <thead class="table-primary text-center">
                        <tr>
                            <th style="width: 5%">No</th>
                            <th style="width: 25%">Nama</th>
                            <th style="width: 15%">NIM</th>
                            <th style="width: 20%">Pembimbing Utama</th>
                            <th style="width: 25%">Judul Tesis</th>
                            <th style="width: 10%">Aksi</th>
                        </tr>
                    </thead>
                    <tbody>
        `;

        // Looping untuk setiap baris data
        rekaptesisRows.forEach((r, index) => {
            const [status, no, nama, nim, pembimbing] = r;
            const COL_JUDUL_TESIS = 10;
            const judulTesis = r[COL_JUDUL_TESIS] || "";
            const judul = judulTesis;
            
            const encodedParams = new URLSearchParams({ nama, nim, pembimbing, judul, role: userRole }).toString();

            // Tambahkan baris <tr> untuk setiap mahasiswa
            html += `
                        <tr>
                            <td class="text-center">${index + 1}</td>
                            <td class="fw-bold">${nama}</td>
                            <td class="text-center">${nim}</td>
                            <td>${pembimbing}</td>
                            <td><small><em>${judul}</em></small></td>
                            <td class="text-center">
                                <a href="tesis/page_rekaptesis.html?${encodedParams}" class="btn btn-primary btn-sm w-100">
                                    <i class="bi bi-card-checklist"></i> Lihat Nilai
                                </a>
                            </td>
                        </tr>
            `;
        });

        // Tutup tag tabel
        html += `
                    </tbody>
                </table>
            </div>
        `;

        document.getElementById("rekaptesisList").innerHTML = html;

    } catch (err) {
        console.error("Error loading rekap tesis data:", err);
        document.getElementById("rekaptesisList").innerHTML =
            `<div class="alert alert-danger">Gagal memuat data rekap Tesis.</div>`;
    }
}