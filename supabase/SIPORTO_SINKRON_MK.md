# SIPORTO sebagai sumber tunggal mata kuliah — panduan sinkronisasi

Untuk chat/pekerjaan **Lapor Geodesi** (transparansi nilai) dan **Sistem Asisten** (daftar MK/kelas). Dokumen ini hanya
menjelaskan cara membaca data MK dari SIPORTO; perubahan di schema lain dikerjakan di chat masing-masing.
Migrasi sumber: `supabase/migrations/20261123000600_siporto.sql` (23 Nov 2026).

## 1. Model data di SIPORTO

| Tabel | Isi | Kunci |
|---|---|---|
| `siporto.kurikulum` | S1-2021, S1-2026, S2-2021, S3-2021 (bisa ditambah admin) | `id` teks `S1-2026` |
| `siporto.mata_kuliah` | Katalog MK per kurikulum: kode, nama, nama_en, sks, semester (kurikulum), sifat W/P/PW/U, aktif, `sumber_sipintas` (skripsi/tesis/disertasi) | `id uuid`; unik (`kurikulum_id`, `kode`) |
| `siporto.mk_ekuivalen` | MK kurikulum baru ↔ MK kurikulum lama (padanan, untuk time series) | (`mk_id`, `mk_lama_id`) |
| `siporto.penawaran` | MK yang **berjalan** pada satu semester | `id uuid`; unik (`semester`, `mk_id`) |
| `siporto.pengampu` | Dosen pengampu penawaran (berurutan) → `core.orang` | (`penawaran_id`, `orang_id`) |
| `siporto.pengaturan` | `semester_aktif` (mis. `2026-1`) | satu baris |

* Kode semester SIPORTO: `YYYY-1` = Gasal YYYY/YYYY+1, `YYYY-2` = Genap YYYY/YYYY+1.
* Kode MK **tidak** unik lintas kurikulum → pakai `mk_id` (uuid) atau pasangan (`kurikulum_id`, `kode`) sebagai kunci.
* Ada kode di luar pola TKD/TKGD: `UNU1001` (Pendidikan Agama Islam, dari data lama), `TANPAKODE-S2-04` (Filsafat Ilmu S2),
  kode universitas K2026 (`UNKU…`). Sistem lain yang memakai regex kode ketat harus menyaring atau melonggarkan regex-nya.
* MK yang sudah dipakai tidak dihapus, hanya `aktif = false`; penawaran lama tetap menunjuk MK tersebut.
* Semua tabel RLS tanpa grant — **jangan** membaca tabel `siporto.*` langsung dari browser atau dari RPC lain secara bebas.

## 2. Fungsi baca untuk sistem lain

```sql
private.sp_mk_semester(p_semester text default null)   -- null = semester aktif SIPORTO
returns table (semester text, jenjang text, kurikulum_id text, mk_id uuid, kode text, nama text, sks smallint,
               semester_kurikulum smallint, pengampu jsonb)  -- pengampu = [{orang_id, email, kode_dosen, nama, urutan}]
```

* `SECURITY DEFINER`, pemilik `postgres`, **tidak** di-grant ke `authenticated`/`anon`. Panggil dari RPC `SECURITY DEFINER`
  di schema sistem lain (yang juga dimiliki `postgres`) setelah RPC itu memeriksa hak pengguna.
* Hanya MK yang ditawarkan (ada di `siporto.penawaran`) pada semester itu; termasuk MK skripsi/tesis bila ditawarkan.
* Tambahan fungsi baca baru (mis. katalog per kurikulum) sebaiknya dibuat di `private` dengan nama `sp_…` lewat migrasi SIPORTO
  berikutnya, bukan dengan membaca tabel siporto langsung dari schema lain.

### Konversi semester

| Sistem | Format | Ke SIPORTO |
|---|---|---|
| Lapor Geodesi `masa_transparansi` | `semester` Gasal/Genap + `tahun_akademik` 2026 | `tahun_akademik || case semester when 'Gasal' then '-1' else '-2' end` |
| Sistem Asisten `periode.nama` | `Gasal 26/27` | `'20' || substring(nama from 7 for 2) || case when nama like 'Gasal%' then '-1' else '-2' end` |

## 3. Pola yang disarankan

### Lapor Geodesi — transparansi nilai
1. RPC baru mis. `laporgeodesi.mk_transparansi()` → `select … from private.sp_mk_semester(<semester masa transparansi>) where jenjang = 'S1'`
   (atau semua jenjang), urut nama. Formulir mahasiswa memakai daftar ini, bukan `laporgeodesi.mata_kuliah`.
2. Saat mengajukan, simpan `mk_siporto uuid` (kolom baru, boleh null untuk data lama) + salinan teks kode/nama MK.
3. **Dosen tujuan otomatis** dari `pengampu` (maks 3, sesuai aturan lama); mahasiswa tidak perlu memilih dosen lagi bila MK sudah
   punya pengampu. Aturan "dosen pertama yang menanggapi mengunci" tetap.
4. `laporgeodesi.mata_kuliah` dibiarkan untuk data lama (101 MK), atau ditandai tidak aktif setelah formulir pindah.

### Sistem Asisten — daftar MK & kelas
1. `sistemasisten.kelas.kode_mk` berelasi ke `sistemasisten.mata_kuliah(kode)` dengan regex `^[A-Z]{2,5}[0-9]{5,7}$`.
   Pilihan termudah: RPC admin `sistemasisten.sinkron_mk_siporto(p_periode uuid)` yang meng-upsert
   `(kode, nama, sks, semester_kurikulum)` dari `private.sp_mk_semester(<semester periode>)` ke `sistemasisten.mata_kuliah`
   (lewati kode yang tidak cocok regex dan laporkan jumlahnya).
2. Formulir dosen "ajukan kelas": tampilkan MK yang ia ampu pada semester periode (`pengampu @> [{"orang_id": …}]`) di urutan atas,
   MK lain di bawahnya.
3. Jangan menulis balik ke SIPORTO dari Sistem Asisten. Pengampu dikelola di SIPORTO (Kelola → Penawaran & pengampu, impor CSV
   `kode_mk;dosen_1;dosen_2;dosen_3;catatan`).

## 4. Contoh

```sql
-- di migrasi Lapor Geodesi / Sistem Asisten (dijalankan sebagai postgres)
create or replace function laporgeodesi.mk_transparansi()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_sem text;
begin
  -- … periksa hak pengguna lebih dulu (mahasiswa/dosen terdaftar) …
  select m.tahun_akademik || case m.semester when 'Gasal' then '-1' else '-2' end into v_sem from laporgeodesi.masa_transparansi m;
  return coalesce((select jsonb_agg(jsonb_build_object('mk_id', x.mk_id, 'kode', x.kode, 'nama', x.nama, 'sks', x.sks,
                                                       'jenjang', x.jenjang, 'pengampu', x.pengampu) order by x.jenjang, x.nama)
                   from private.sp_mk_semester(v_sem) x), '[]');
end $$;
revoke all on function laporgeodesi.mk_transparansi() from public, anon;
grant execute on function laporgeodesi.mk_transparansi() to authenticated;
```

## 5. Yang perlu dipastikan sebelum sinkronisasi
* Admin SIPORTO (superadmin, cecep.pratama@) sudah mengisi **penawaran semester berjalan** beserta pengampunya
  (Kelola → Penawaran & pengampu; bisa unduh CSV semester lalu, sunting, impor ke semester baru).
* Katalog Kurikulum 2026 S1 sudah diimpor (Kelola → Mata kuliah → Impor batch, berkas
  `siporto/assets/template/mk_kurikulum2026_S1.csv`). S2/S3 Kurikulum 2026 belum ada datanya — sementara memakai Kurikulum 2021.
* `semester_aktif` SIPORTO sudah benar (Kelola → Semester & pengaturan).
