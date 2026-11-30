# Peta fitur web ke Flutter

Kolom “web” mengikuti route dan source yang aktif di `4823d8b`. “Mobile” adalah rancangan rute internal. `P0` ialah scope pilot inti, `P1` ialah paritas rilis, `P2` ialah pengembangan lanjutan. Prioritas ini terpisah dari severity temuan di [audit](SYSTEM-AUDIT.md). Rute yang berbagi shell tetap mempunyai guard identitas, status dan role.

## Fitur dengan jalur aktif

| Role | Web dan sumber | Pengalaman dan rute mobile | Tahap |
|---|---|---|---|
| Publik | `/` redirect ke login, `/login`, `/register`, `/pending`, fallback `/:pathMatch(.*)*` | `/login`, `/register` sesuai konfigurasi, `/pending` dengan cek status, layar rute tak dikenal dengan jalan pulang. Buka tab role setelah bootstrap. | P0 · 01 |
| Anggota | `/qr-saya`, `QRCard.vue`, `get_my_qr_token` | `/anggota` dengan CTA fullscreen `/anggota/qr`, simpan/share PNG lewat aksi sadar, dukungan QR kartu lama. | P0 · 02 |
| Anggota | `/riwayat`, `RiwayatView.vue` | `/anggota/kehadiran` dari beranda/profil, filter tanggal opsional pada UI, status dan detail sesi tetap terlihat. Route web ada meski tab saat ini memberi ruang untuk Qur’an/amalan/catatan. | P0 · 02 |
| Anggota | `/profil`, `ProfilView.vue` | `/anggota/profil`, info grup, edit data yang diizinkan, ganti password, logout. Perubahan email mengikuti lifecycle Auth. | P0 · 01 |
| Anggota | `/amalan`, `/amalan/kalender`, `/amalan/progress` | `/anggota/amalan` dengan segmen Hari ini, Kalender, Progres. Route detail tanggal `/anggota/amalan/hari/:date`. | P1 · 04 |
| Anggota | `/quran`, `/quran/:nomor`, `/quran/:nomor/tafsir` | `/anggota/quran` → `/anggota/quran/:nomor` → `/anggota/quran/:nomor/tafsir`. Pencarian, bookmark dan kontrol audio konsisten. | P1 · 04 |
| Anggota | `/catatan`, `/catatan/tambah`, `/catatan/:id`, `/catatan/:id/edit` | `/anggota/catatan` dengan editor privat dan detail, child path `baru`, `:id`, `:id/edit`. | P1 · 04 |
| Anggota | `/riwayat-penilaian` via Profil | `/anggota/hasil-asa` dari beranda/profil dengan periode dan dua skor saja. | P1 · 05 |
| Murabbi | `/beranda`, `/scan-absen`, `/riwayat-sesi` | `/mentor` untuk status dan mulai/akhiri, `/mentor/scan` untuk kamera dan konfirmasi, `/mentor/sesi` untuk daftar dan `/mentor/sesi/:id` untuk detail/snapshot. | P0 · 02 |
| Murabbi | `/anggota-saya`, `/tambah-anggota` | `/mentor/anggota` dengan detail anggota dan `/mentor/anggota/tambah` untuk klaim anggota aktif tanpa grup. | P0 · 03 |
| Murabbi + Super Admin | `/monitoring-amalan`, `/monitoring-amalan/:userId`, monitoring/detail PDF | `/mentor/amalan` dan `/pengelola/amalan` dengan child `:userId`. Scope mentor satu grup, Super Admin filter grup. PDF bulanan ringkasan dan detail. | P1 · 04/06 |
| Murabbi | `/penilaian`, `/penilaian/tambah`, `/penilaian/tambah/:userId` | `/mentor/asa` → `/mentor/asa/:userId` atau pilih dari daftar. Periode, urutan skor, form manual, nilai otomatis, hasil batch per orang, PDF kelompok. | P1 · 05/06 |
| Super Admin | `/dashboard`, sesi aktif, tren 7 hari, rekap dan distribusi grup | `/pengelola` dengan kartu metrik, sesi aktif → `/pengelola/sesi/:id`, ringkasan grup dan indikator pembaruan. | P0 · 03 |
| Super Admin | `/dashboard/murabbi`, `/dashboard/kelompok` | `/pengelola/operasional/murabbi` dan `/pengelola/operasional/kelompok`. Penugasan, tambah/edit, dan hapus yang memenuhi syarat. | P0 · 03 |
| Super Admin | `/dashboard/akun`, `/dashboard/approval` | `/pengelola/operasional/akun` dan `/pengelola/operasional/approval`. Search, filter, edit, buat, set status, badge pending. | P0 · 03 |
| Super Admin | `/dashboard/laporan` | `/pengelola/laporan` → Absensi, tanggal/grup/status, preview dan share XLSX/PDF. | P1 · 06 |
| Super Admin | `/dashboard/asa`, `/dashboard/penilaian` | `/pengelola/asa` → Ringkasan dan `/pengelola/asa/periode`. Distribusi/ranking/filter grup, pilih tanggal, set aktif, PDF. | P1 · 05/06 |
| Super Admin | `/dashboard/pengaturan` | `/pengelola/profil` di menu Operasional, edit nama dan telepon. | P0 · 01 |

Grade B/C dan seterusnya dipakai pada UI berwenang. Bagian “Hasil ASA” anggota menampilkan kehadiran dan amalan saja. Mobile shell, validasi ID, dan rute tersarang dijabarkan di [Sistem UI/UX](UI-UX-SYSTEM.md).

## Matriks hak akses yang dituju

Kolom berikut menyatakan izin produk. Audit hak server aktual ada di [kontrak](SUPABASE-CONTRACT.md).

| Kemampuan | Anggota | Murabbi | Super Admin |
|---|---|---|---|
| Akun | Profil sendiri, sign-up sesuai konfigurasi | Sesi sendiri dan perangkat | Approve/reject, buat/edit/aktif/nonaktif, role dan grup |
| Kelompok | Afiliasi yang tampil di profil | Grup sendiri, anggota dan calon belum berkelompok yang layak | Semua grup dan penugasan mentor/anggota |
| QR dan attendance | Kartu milik sendiri; riwayat milik sendiri | Scan, buka/tutup, koreksi/hapus dan pantau grup sendiri | Monitoring/report lintas grup. Web tidak menyediakan scanner Super Admin |
| Amalan | Tulis sendiri, kalender/progres | Baca grup sendiri | Baca semua grup |
| Catatan & bookmark | Milik sendiri | — | — |
| ASA | Dua skor milik sendiri | Nilai peserta grup sendiri, termasuk input empat field dan catatan | Kelola periode, baca ranking dan detail sesuai scope |
| Ekspor | PNG QR sendiri | PDF amalan dalam grup, PDF nilai grup | PDF amalan, ranking ASA, XLSX/PDF absensi lintas grup |

## Rencana, jejak lama dan alur operator

| Status | Bukti dan keputusan |
|---|---|
| **Bagian fitur sudah ada** | Posttest sebagai skor manual dan impor. Mobile mempertahankan baca/simpan skor yang sudah ada melalui penilaian. Pretest dan pengerjaan Posttest baru memerlukan kebutuhan produk, model attempt, validasi jawaban dan kebijakan akses. |
| **Direncanakan di dokumen awal** | Filter angkatan, rekap kumulatif per peserta dan UI buka/tutup sesi lintas grup oleh Super Admin (PRD FR-18), email approval dari README, output ijazah dari rencana penilaian. Prioritas P2 bila diperlukan setelah paritas. |
| **Oportunitas native** | Push opt-in, local unlock biometrik, cache publik Qur’an, draft per tanggal dan offline terbatas. Rilis awal memilih secure session, haptik scanner serta cache Qur’an. Push dan sinkronisasi mutasi offline penuh tetap P2. |
| **Kode tersisa tanpa jalur aktif** | `usePenilaian.upsertPenilaian`, wrapper `useAuth` dan `useSupabase`, overload kalkulasi 2 argumen, dan `penilaian_user_view` tanpa pemanggil di `src`. Cek pemanggil eksternal di lingkungan staging sebelum menghapus kontrak lama. |
| **Digantikan** | `html2canvas` dan panduan README terkait download digantikan oleh Canvas manual di `QRCard.vue`. Flow web dan dua status onboarding hidup berdampingan. Snapshot lama sebelum perluasan ASA/amalan dipakai sebagai histori. |
| **Operasi batch** | Provisioning cohort, seed mentor/kelompok dan impor/koreksi Posttest dari `scripts/`. Alat operator terpisah dari aplikasi mobile dan bukan bootstrap resmi untuk pengujian. |
