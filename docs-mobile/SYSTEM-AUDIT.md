# Audit sistem Halaqah

**Baseline** — Git `4823d8b` (18 September 2026). Audit statis Phase 00, 30 November 2026 WIB. Web Vue dan aplikasi Flutter yang direncanakan memakai backend Supabase bersama. Entri “terimplementasi” berarti alurnya memiliki implementasi di repo. Status konfigurasi cloud, migrasi yang sudah diterapkan, isi data, dan keberhasilan runtime masih perlu dibuktikan di lingkungan terisolasi.

Mulai dari [Peta fitur dan rute](FEATURE-MAPPING.md) untuk inventaris lengkap. Gunakan [Logika bisnis](BUSINESS-LOGIC.md) untuk aturan dan [Kontrak Supabase](SUPABASE-CONTRACT.md) untuk implementasi serta batas keamanan. Keputusan produk dan desain ada di [PRD mobile](MOBILE-PRD.md), [Sistem UI/UX](UI-UX-SYSTEM.md), dan [Arsitektur Flutter](FLUTTER-ARCHITECTURE.md). Eksekusi berikutnya mengikuti [Panduan agen mobile](AGENTS.md) dan [Prompt sprint](SPRINT-PROMPT.md).

## Bukti dan urutan sumber

| Sumber | Cara dipakai |
|---|---|
| `graphify-out/GRAPH_REPORT.md` dan arsip `2026-08-15` | Indeks simbol dan kelompok fitur. Snapshot aktif dibangun ulang **2 Desember 2026** dari `d3d447c` dengan `.graphifyignore` pada `graphifyy[sql]` 0.9.32, mode `--code-only`: **2.380 node, 2.792 edge, 194 komunitas**, cakupan **133/133 file kode** di `mobile/lib`, `mobile/test`, `mobile/tool`, `src/`, `supabase/`, dan `scripts/` (23 migrasi + `seed.sql`). Dokumen skill, dokumen berisi identitas peserta, backup, provisioning, seed report, dan ekspor biner dikecualikan; node dokumen lama tidak diekstraksi ulang karena tidak ada backend LLM. Arsip `2026-08-15` (`3066ed16`) dan `ff34b0b2` dipertahankan sebagai pembanding. Bukti sanitasi dan cakupan ada di [Sprint 00 audit](../docs-tahfidz/SPRINT-00-AUDIT.md). |
| `src/`, `package.json`, `public/sw.js`, `vercel.json` | Bukti rute aktual, perilaku antarmuka, request, dependensi, dan shell web. |
| `supabase/migrations/`, `supabase/functions/admin-create-user/index.ts`, pengaturan relevan `supabase/config.toml` | Kontrak yang dapat direkonstruksi dari repo. Urutkan migrasi dan perhatikan fungsi overload, policy yang tetap hidup, dan perbedaan grants dengan tampilan UI. |
| `scripts/` | Alur provisioning, seeding kelompok/mentor, dan penanganan Posttest sebagai operasi batch. Pembacaan bagian yang menggambarkan proses dan bentuk query, dengan data sumber dan pemetaan identitas dikecualikan. |
| `PRD.md`, `AGENTS.md`, `plan-aplikasi-absensi-qr.md`, `STEPS.md` | Persyaratan awal, batas akses yang diniatkan, dan histori pengiriman web. |
| `README.md`, `PANDUAN-PENGGUNAAN.md`, `REPORT-ANALISA-SISTEM-ROLE.md`, `plan-perbaikan.md`, `PLAN-PERBAIKAN-BUG.md`, `plan-deploy-vercel.md` | Pembanding UX, arsitektur, dan temuan historis. Hasil uji lama menjadi referensi skenario regresi. |
| `plan-manajemen-akun.md`, `PLAN_AMALAN_PENILAIAN.md`, `PLAN_PENILAIAN_ASA.md` | Intensi provisioning, perluasan ibadah, tanggal ASA, rubrik dan laporan, dicocokkan dengan view, composable, Edge Function dan SQL. |

Batas audit meliputi source dan dokumentasi teknis. Credential, data peserta, spreadsheet operasional, laporan provisioning, seed berisi data, backup, dan aset biner dikecualikan. Fase ini menghasilkan dokumentasi. Build web, smoke test browser, reset database, pengujian otorisasi via API, dan profiling perangkat berada di sprint implementasi dengan fixture sintetis.

## Peta sistem

```mermaid
flowchart LR
  UI["Web per role<br/>Vue 3 · Vue Router · Tailwind"] -->|"session dan profil"| P["Pinia authStore"]
  UI --> C["Composable dan query di view"]
  P --> SDK["Client Supabase JS"]
  C --> SDK
  SDK --> AUTH["Supabase Auth"]
  SDK --> PG["PostgREST dan Postgres<br/>RLS · RPC · trigger"]
  SDK --> RT["Realtime Postgres Changes"]
  UI --> EDGE["Edge admin-create-user"]
  EDGE --> AUTH
  EDGE --> PG
  C --> Q["eQuran.id<br/>surat · tafsir · audio"]
  UI --> X["PNG kartu · XLSX · PDF lokal"]
  OPS["Skrip operasional terpisah"] --> AUTH
  OPS --> PG
```

- Web memakai Vite, Vue 3 Composition API, Pinia, Vue Router lazy import, Tailwind, `qrcode`, `html5-qrcode`, Chart.js/`vue-chartjs`, `v-calendar`, SheetJS dan jsPDF/AutoTable. `package.json` menyediakan `dev`, `build`, `preview`. Checklist manual ada di README. `main.js` mendaftarkan service worker dan `vercel.json` mendukung SPA.
- `src/lib/supabase.js` membaca konfigurasi dari variabel Vite. `App.vue` memulihkan sesi saat mount. Auth state, role, status dan profil berada di Pinia. Browser memakai perilaku persist bawaan SDK. Pemeriksaan route menunggu bootstrap lalu menerapkan role/status. PWA menyimpan aset tertentu dan melewati request ke hostname yang mengandung `supabase`.
- Portofolio produk terdiri dari akun dan approval, keanggotaan dan penugasan Murabbi, sesi dan kehadiran QR, Amalan Yaumi, Al-Qur’an, catatan privat, periode dan penilaian ASA, dashboard, serta ekspor. `src/router/index.js` memiliki 38 definisi rute termasuk redirect dan fallback. Sidebar desktop dan bottom nav mobile berasal dari `BottomNav.vue`. Super Admin mendapat sepuluh tujuan pada nav web.
- Statistik dan file ekspor dihitung di browser dari data yang dimuat. Dashboard Super Admin menampilkan jumlah kelompok/Murabbi/anggota aktif, sesi terbuka dan detail peserta, ringkasan per kelompok yang memakai hingga lima sesi terbaru dalam bulan berjalan, dan tren tujuh hari. Tren menghitung seluruh baris attendance, termasuk izin dan alpa. Dashboard aktif mendengarkan perubahan attendance. Riwayat admin menggabungkan sesi dan rekap attendance. Kalender, progres dan monitoring amalan memakai agregasi berbeda sesuai konteks.
- Supabase mendefinisikan sembilan tabel aplikasi dan satu view. Auth memakai trigger pembuatan profil. Realtime dipakai untuk attendance dan amalan. `sessions` masuk publication. Repo tidak menunjukkan subscriber klien untuk events sesi, bucket/akses Storage aplikasi, atau backend push.

## Status dan perbedaan dokumen

| Topik | Implementasi dan implikasi |
|---|---|
| Registrasi mandiri vs akun dikelola | `plan-manajemen-akun.md` mengusulkan provisioning tanpa registrasi. Login masih menautkan ke `/register`, route/approval terpasang, dan konfigurasi lokal mengizinkan signup. Mobile mendukung onboarding dikelola dan menampilkan signup sesuai konfigurasi lingkungan yang diverifikasi. |
| Email approval dan reset | Diagram README menyebut email approval. `approve_user` hanya mengubah status. Panduan meminta bantuan pengelola untuk reset. UI memiliki ganti password saat login, sementara flow recovery email belum terhubung. |
| Riwayat dan skema | Nama aktual sesi ialah `judul_materi`, `is_open`, `dibuka_at`, `ditutup_at`. Catatan berada di `notes`. README menamai sejumlah kolom dan migrasi secara berbeda. File SQL aktual menentukan bentuk kontrak. |
| Sesi Super Admin dan aktivitas mentor | PRD FR-18 mencantumkan buka/tutup sesi lintas grup. Policy sesi memberi Super Admin akses tulis, tetapi UI sesi/scan berada di role admin. Ringkasan aktivitas mentor dari panduan lama kini harus dibaca sebagai daftar sesi dan ringkasan grup. |
| Ekspor dan filter | Laporan absensi memakai tanggal, kelompok dan status lalu mengepak baris per sesi/absen; filter angkatan dan rekap kumulatif per peserta di PRD belum ditemukan. Penilaian dan amalan memiliki handler PDF tersendiri. PNG kartu dirender lewat Canvas manual. |
| ASA | Penilaian berjalan lewat periode, kalkulasi manual dan komponen otomatis. Anggota melihat kehadiran dan amalan pada UI. Rencana sertifikat/ijazah memberi konteks penggunaan nilai; penerbitan sertifikat individual dan modul ujian native belum ditemukan. |
| Artefak lama | `usePenilaian.upsertPenilaian` dan overload kalkulasi 2 argumen masih didefinisikan. Form aktif memakai RPC 7 argumen. Pembacaan anggota memakai tabel dengan proyeksi eksplisit. View “aman” belum dirujuk oleh web. `html2canvas` disebut dokumentasi lama, telah keluar dari dependensi. |
| PWA dan offline | PRD awal mencantumkan PWA di luar scope. Repo kini punya manifest dan service worker. Dukungan data offline, antrean mutasi, biometrik, dan push merupakan peluang mobile. |
| Operasi cohort | `provision-asa-2026.js` dan `seed-mentor-kelompok.js` mengambil data batch, membuat/mencocokkan akun dan kelompok, mengaitkan anggota/mentor, serta menulis laporan. `seed-posttest-asa.js` dan `fix-unmatched-posttest.js` mengisi/memperbaiki nilai dari operasi impor. Skrip nilai mengimpor `pg` yang tidak ada di manifest. Skrip ini tidak menjadi dependensi runtime mobile dan tidak dipakai untuk membuat fixture. |

## Temuan dan dampak ke migrasi

ID berikut dipakai untuk menautkan pengujian kontrak, scope mobile, dan pekerjaan sprint. Prioritas P0 menghambat penggunaan fitur terkait dengan data nyata sampai batas server terbukti. P1 memerlukan perbaikan atau keputusan konsistensi sebelum fitur tersebut masuk rilis.

| ID | Temuan berbasis source | Dampak dan pekerjaan |
|---|---|---|
| A01 · P0 | Policy update profil sendiri pada `00001` dan policy update admin pada `00007` tidak membatasi kolom sensitif. `profiles` juga bisa dibaca semua admin menurut `00002`. Guard UI menjaga route; `get_current_user_role()` membaca role. | Verifikasi grants dan policy aktual. Lindungi role, status, token dan pergantian kelompok dengan allowlist/endpoint spesifik. Cakup baca PII dan kebutuhan kandidat belum berkelompok. |
| A02 · P0 | `get_penilaian_with_profile` dan dua overload `calculate_penilaian` berstatus `SECURITY DEFINER` tanpa pengecekan role/scope di body yang tercatat. Filter `p_group_id` berasal dari pemanggil. | Pastikan scope berdasarkan caller tepercaya, role, status, dan grup target. Verifikasi kedua overload dan privilege eksekusi. |
| A03 · P0 | `penilaian_user_view` di `20260918041815` tidak menyetel `security_invoker` atau filter pemilik. Tabel dasar memberi peserta SELECT baris sendiri. Source web memproyeksikan dua skor tetapi grant kolom penilaian untuk peserta belum terlihat pada migrasi. | Tentukan kontrak read peserta yang terisolasi server-side dan pertahankan query web yang sah melalui transisi kompatibel. Uji tabel, view, dan RPC. |
| A04 · P0 | `daily_worship_logs` memiliki izin SELECT global untuk admin/super admin (00006). Query UI membatasi daftar atau detail mentor, bukan izin server. `admin-create-user` mengecek role saja dan mengembalikan `profile` lewat `select()` menggunakan client berprivilege server, tanpa allowlist kolom keluaran. | Scope baca amalan per grup, minimalkan data sensitif dan periksa respons provisioning, termasuk kemungkinan kolom QR ikut terkirim. |
| A05 · P0 | Insert attendance memeriksa role dan grup. SQL tidak memeriksa sesi masih terbuka, target aktif, atau pengikat `scanned_by` ke caller. Update policy memeriksa scope baris lama dan role pada baris baru. Cabang SELECT attendance untuk grup pada `00009` tidak memeriksa role admin. Role/status juga tidak ditegakkan seragam di semua jalur dengan JWT lama. | Buktikan isolasi riwayat sesama anggota, tutup race sesi dan terapkan invariant status, aktor, target dan grup di server sebelum alur scan tulis dipakai di production. |
| A06 · P1 | Lookup NIM mengembalikan email sebelum auth. Update email Auth dan profil dua request. `admin-create-user` mengabaikan `group_id: null` saat update meski UI mengirim untuk melepas grup. | Pertahankan login yang dibutuhkan, minimalkan pengungkapan identitas, dan tetapkan kontrak email/pemindahan yang konsisten. |
| A07 · P1 | Kalkulasi ASA memakai grup saat ini untuk denominator, sementara numerator menghitung semua sesi hadir pada tanggal ASA. NULL pada argumen manual membuat 7-arg menjadi 0/teks kosong. Batch menimpa nilai manual/import hingga gagal sebagian. | Uji perpindahan grup dan keputusan bisnis historis. Dalam mobile, pramuat nilai dan pisahkan input manual yang masih kosong dari nilai 0. Tampilkan field yang akan diubah dan hasil per anggota. |
| A08 · P1 | Satu periode aktif hanya dijaga oleh dua update di klien, default true. Penggantian `periode` lewat tahun baru dan penghapusan settings bisa memutus referensi logis karena kolom nilai tanpa FK ke settings. | Tangani nol/lebih dari satu periode, verifikasi keunikan dan langkah konfigurasi, rancang kompatibilitas data lama. |
| A09 · P1 | Query tanggal campur zona lokal dan pemotongan ISO UTC. Riwayat anggota memakai inner join ke grup/sesi yang terlihat sehingga riwayat pascapindah grup bisa hilang. Migrasi terakhir menghapus policy rekursif, belum memberi kontrak riwayat antargrup. | Gunakan tipe tanggal kalender, uji pergantian hari/bulan dan zona event, rekonsiliasi riwayat historis yang seharusnya terlihat. |
| A10 · P1 | Laporan, monitoring dan ranking berpotensi kena batas ukuran hasil PostgREST. Sebagian read menangkap error sebagai data kosong. Beberapa ekspor memanggil `doc.autoTable` melalui import efek samping. | Buktikan jumlah baris, halaman, dan hasil ekspor web pada fixture. Di Flutter bedakan empty/error, batasi query dan ukur file nyata. |
| A11 · P1 | Sinkronisasi Murabbi hanya melakukan trigger setelah update role/grup. Kelola Kelompok menjalankan urutan tulis terpisah untuk grup dan profil. Penghapusan mengosongkan assignment sebelum menghapus grup. | Verifikasi efek parsial, benturan mentor, dan pencegahan hapus grup dengan sesi. Jaga invariant saat web dan mobile menulis bersamaan. |
| A12 · P1 | Debounce amalan bisa membuang edit saat pindah tanggal, dan request lama bisa kembali setelah ganti konteks. `getBulanan` memakai akhir bulan lokal yang dikonversi menjadi UTC. | Kunci mutation ke user/tanggal dan snapshot form, sortir revisi, beri akses retry. |

Detail temuan berasal dari repo. Kondisi live dapat berbeda karena grants, owner, setting Auth, API row limit, atau hotfix yang belum tercatat. Semantik view dan RLS mengikuti PostgreSQL. [Dokumentasi CREATE VIEW](https://www.postgresql.org/docs/current/sql-createview.html)

## Perubahan sejak laporan QA sebelumnya

- Temuan lama tentang deep link kalender sudah ditangani di kode melalui pembacaan `route.query.tanggal`. Perlindungan revisi simpan sudah ada, dengan kehilangan perubahan saat pindah tanggal masih berpotensi terjadi (A12).
- Laporan absensi memeriksa urutan tanggal dan daftar sesi kosong sebelum query attendance. Hapus grup kini memeriksa sesi dan mencoba melepas profil, dengan risiko hasil parsial (A11).
- Dashboard saat ini mengambil semua sesi yang masih terbuka tanpa filter tanggal hari ini. Karena itu sesi lintas tengah malam tetap bisa tampil. Riwayat mentor memfilter sesi tertutup secara eksplisit.
- Mandat PRD terkait historis riwayat peserta perlu uji setelah perpindahan grup (A09). Akses rute langsung masih ada walau `/riwayat` tidak tercantum pada tab user saat ini.
