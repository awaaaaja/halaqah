# Serah terima Halaqah ke staging

**Uji Tahfidz 0.1.3 (2005).** APK ARM64 berukuran 15,01 MB dengan pembuatan akun Super Admin aktif. Pilot staging menunggu pemilihan grup melalui Pengaturan Tahfidz. [Unduh APK uji](../mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-0.1.3-uji.apk) · [Langkah uji Tahfidz](../docs-tahfidz/SPRINT-09-11-STAGING.md)

**Status saat ini.** Migrasi tercatat sudah diterapkan ke Supabase staging `svuncbjrchcqjxelvgpp`. Bukti pada commit `13de727` mencatat 83/83 pemeriksaan Data API lulus. Paritas laporan web dan Flutter sudah diverifikasi dengan fixture staging. Uji perangkat, konfirmasi email, dan distribusi toko masih terbuka. [Bukti staging](#bukti-staging--1-desember-2026) · [Uji lanjutan](#uji-lanjutan-staging)

Kandidat staging **0.1.1 (2003)** memakai ARM64, Android API 24 ke atas, dan tanda tangan internal yang sudah diverifikasi. Absensi, operasional, monitoring amalan, ASA, dan laporan aktif. Pendaftaran dan perubahan email tetap nonaktif. [Unduh APK staging 0.1.1](../mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-0.1.1-reports.apk)

## 1. Pastikan target dan akses

| Yang disiapkan | Pemeriksaan sebelum mulai |
|---|---|
| Supabase staging | Cocokkan nama, Project Ref, dan URL dengan Dashboard Supabase. Pastikan proyek tersebut terpisah dari produksi. Nama flavor aplikasi dan keberadaan publishable key saja belum membuktikan bahwa proyeknya staging. |
| Akses pengelolaan | Jalankan CLI dengan akun yang memiliki akses migrasi ke proyek staging. Publishable key digunakan oleh web dan Flutter saat menguji RLS dengan akun sintetis. |
| Web pendamping | Siapkan satu build dari revisi yang sama dengan migrasi dan APK. Set `VITE_SUPABASE_URL` dan `VITE_SUPABASE_ANON_KEY` ke proyek staging yang sama. |
| Konfigurasi mobile | Siapkan `mobile/staging.local` dari [contoh konfigurasi](../mobile/config.example.json). Isi `APP_ENV=staging`, `SUPABASE_URL` dan `SUPABASE_PUBLISHABLE_KEY`. Simpan konfigurasi di file lokal yang diabaikan Git dan gunakan sesi Auth peserta untuk pengujian izin. |

Catat commit atau revisi yang dibangun, Project Ref staging, dan URL web staging di bukti uji. Simpan password akun sintetis di kanal privat. Pembuktian izin memakai sesi peserta, Murabbi, dan Super Admin melalui klien atau Data API.

## 2. Periksa dan terapkan migrasi

Jalankan dari root repo. Contoh PowerShell memakai Supabase CLI v3. Pada CLI yang masih menggunakan `--linked` untuk operasi database, link proyek staging dengan `supabase link --project-ref $stagingRef`, lalu ganti `"--remote=$stagingRef"` dengan `--linked` pada perintah database dan daftar migrasi. [Referensi Supabase CLI](https://supabase.com/docs/reference/cli/supabase-db-push)

```powershell
supabase --version
supabase login
supabase projects list

$stagingRef = Read-Host 'Project Ref staging yang sudah diperiksa di Dashboard'
if ([string]::IsNullOrWhiteSpace($stagingRef)) { throw 'Project Ref staging wajib diisi.' }

supabase migration list "--remote=$stagingRef"
supabase db push "--remote=$stagingRef" --dry-run
```

Untuk staging yang sudah mengikuti baseline sebelumnya, dry-run menampilkan lima migrasi berikut, atau migrasi yang masih tertunda. Jika semuanya sudah diterapkan, dry-run tidak menjadwalkan migrasi. Jika riwayat lokal dan staging berbeda, periksa selisih dan asalnya sebelum menjalankan push.

| Versi | Hasil yang diperiksa |
|---|---|
| [`20261201090000`](../supabase/migrations/20261201090000_harden_asa_and_worship.sql) | Anggota membaca dua skor miliknya lewat `penilaian_user_view`. Staf membaca tabel skor mentah sesuai scope. Murabbi membaca amalan grupnya. Satu periode ASA dapat aktif. |
| [`20261201091000`](../supabase/migrations/20261201091000_harden_profile_and_attendance.sql) | Profil, persetujuan dan QR memakai role serta status akun yang berlaku. Absensi baru memerlukan sesi terbuka, pemindai yang sesuai, dan peserta aktif di grup sesi. Riwayat sendiri tetap tersedia setelah pindah grup. |
| [`20261201092000`](../supabase/migrations/20261201092000_atomic_group_operations.sql) | Penggantian Murabbi dan penghapusan grup berjalan atomik. Penugasan baru menolak Murabbi ganda dan riwayat sesi mencegah penghapusan grup. |
| [`20261201093000`](../supabase/migrations/20261201093000_sync_confirmed_email.sql) | Email profil mengikuti email yang sudah disimpan Supabase Auth. Login NIM menggunakan email Auth. |
| [`20261201100000`](../supabase/migrations/20261201100000_fix_sync_murabbi_search_path.sql) | Perbaikan dari §4: trigger `sync_murabbi_group` memakai `groups` tanpa skema, sehingga penggantian Murabbi dan hapus grup beranggota lewat RPC ber-`search_path` kosong gagal `42P01`. Migrasi ini mengualifikasi `public.groups` dan mengunci `search_path` trigger. |

Setelah target dan daftar migrasi cocok, jalankan push lalu periksa riwayatnya lagi.

```powershell
supabase db push "--remote=$stagingRef"
supabase migration list "--remote=$stagingRef"
```

Keempat versi penguatan dan perbaikan `20261201100000` harus tampil pada riwayat remote. Periksa periode lama setelah migrasi. Periode aktif tanpa tanggal dinonaktifkan. Jika ada beberapa periode aktif yang valid, semuanya dinonaktifkan agar operator dapat memilih satu periode yang benar. Verifikasi periode melalui **Dashboard → Pengaturan ASA**. Periksa skor legacy tanpa settings dan penugasan Murabbi ganda bila ada. Migrasi mempertahankan baris lama tersebut.

## 3. Samakan versi backend dan web

1. Pastikan staging memakai versi [Edge Function `admin-create-user`](../supabase/functions/admin-create-user/index.ts) dari revisi ini sebelum menguji provisioning akun. Jika staging masih memakai versi lama, jalankan `supabase functions deploy admin-create-user --project-ref $stagingRef`. Uji dengan sesi Super Admin aktif dan akun uji yang perannya tidak berhak. [Deploy Edge Functions](https://supabase.com/docs/guides/functions/deploy)
2. Rilis web pendamping segera setelah migrasi. Web lama mengambil skor anggota dari tabel dasar. Web pada revisi ini mengambilnya dari view terbatas. Uji kembali login web dan hasil ASA sebelum membuka staging ke tester. Jika kontrak gagal, pertahankan flag mobile yang terkait di posisi nonaktif dan perbaiki dengan migrasi maju. [Runbook rilis dan pemulihan](RELEASE-RUNBOOK.md)
3. Periksa publikasi Realtime untuk `sessions`, `attendances`, dan `daily_worship_logs`. Untuk uji konfirmasi email mobile, daftarkan `id.halaqah.mobile.staging://auth-callback` di pengaturan Redirect URLs dan cocokkan juga URL web staging. Nyalakan alur email setelah alamat uji dan pengiriman email staging siap. [Redirect URLs Supabase Auth](https://supabase.com/docs/guides/auth/redirect-urls)

## 4. Jalankan skenario staging

Siapkan dua grup sintetis A dan B, satu Murabbi aktif per grup, satu Super Admin aktif, satu anggota aktif per grup, satu calon aktif tanpa grup, dan akun uji pending serta nonaktif. Gunakan tanggal uji yang sama di web dan Flutter.

| Skenario | Hasil yang harus terlihat |
|---|---|
| Login dan status | NIM dan email membuka shell yang sesuai. Akun pending tetap menunggu. Setelah persetujuan dan refresh, akun aktif masuk. Akun nonaktif dan tautan lintas role diblokir. |
| Akun dan grup | Murabbi A hanya bisa menugaskan calon aktif ke grup A. Super Admin dapat mengganti Murabbi. Kegagalan penugasan mempertahankan penugasan sebelumnya. Grup yang punya sesi tidak bisa dihapus. |
| Absensi | Buka sesi grup A. Dua klien mengonfirmasi QR peserta A dan hanya satu entri tersimpan. QR peserta B atau peserta nonaktif ditolak. Konfirmasi setelah sesi ditutup ditolak. Setelah peserta pindah grup, riwayat miliknya tetap tampil. |
| Privasi amalan | Dalam monitoring, Murabbi A dapat membaca amalan grup A dan tidak menerima baris grup B. Murabbi B dapat membaca grupnya, Super Admin dapat membaca kedua grup, dan anggota dapat membaca amalan sendiri. Draf tersimpan ke tanggal asal saat berganti hari. |
| ASA dan kerahasiaan | Dua sesi pada hari yang sama dengan satu hadir menghasilkan **50**. Dua log bernilai **35** dan **24,5** menghasilkan **85**. Hitung ulang mempertahankan Posttest yang tidak diedit. Anggota hanya melihat dua skor miliknya. Coba kedua overload kalkulasi dengan sesi anggota, Murabbi yang tak berhak, dan staf yang baru dinonaktifkan. Operasi harus ditolak. |
| Periode ASA | Operator mengaktifkan satu periode bertanggal valid. Periode kosong gagal diaktifkan. Setelah berganti periode, hanya satu periode tercatat aktif. |
| Email | Sebelum konfirmasi, login NIM tetap memakai email lama. Setelah konfirmasi, profil dan login NIM memakai email baru. |
| Laporan dan Realtime | Bandingkan filter yang sama di web dan Flutter. Jumlah sesi, baris absen, dan status pada pratinjau/XLSX/PDF konsisten. Sesi kosong tetap muncul saat semua status dipilih. Setelah koneksi putus lalu kembali, daftar menampilkan keadaan terbaru. |

Uji izin menggunakan respons backend. Query tabel dengan RLS dapat berhasil dengan **nol baris** ketika seluruh data berada di luar scope. RPC atau mutasi yang dilarang harus gagal dan keadaan data tetap sama. Uji izin sebelum mengaktifkan fitur terkait. [Matriks kontrak lengkap](SUPABASE-CONTRACT.md#6-matriks-verifikasi-staging)

## 5. Siapkan APK untuk uji perangkat

APK ARM64 release dipakai untuk uji alur di perangkat dan mengukur ukuran unduhan. Gunakan build profile untuk pengukuran startup, frame, dan operasi kamera. Flag dibaca saat build sehingga perubahan memerlukan APK baru.

| Flag | Aktifkan setelah |
|---|---|
| `ALLOW_SIGNUP` | Alur pendaftaran staging, konfirmasi sesuai konfigurasi Auth, dan status pending siap diuji. |
| `ALLOW_EMAIL_CHANGE` | Redirect dan sinkronisasi email terverifikasi. |
| `ALLOW_ATTENDANCE_WRITES` | Izin role/grup, sesi terbuka/tertutup dan deduplikasi terbukti. |
| `ALLOW_OPERATIONS_WRITES` | Provisioning, approval dan mutasi grup lulus. |
| `ALLOW_WORSHIP_MONITORING` | Pembacaan lintas grup ditolak untuk Murabbi. |
| `ALLOW_ASA_ACCESS` | Role, proyeksi dua skor, kedua overload, periode dan hasil hitung lulus. |
| `ALLOW_REPORTS` | Izin dan filter sumber data lulus. Gunakan build uji untuk membandingkan pratinjau dan file ekspor Flutter dengan web. Ekspor amalan atau ASA juga memerlukan flag modulnya. |

Dari `mobile/`, buat APK dan berikan kepada pemilik aplikasi bersama akun uji dan daftar flag yang aktif.

```powershell
flutter build apk --release --flavor staging --split-per-abi --target-platform android-arm64 --dart-define-from-file=staging.local
```

APK baseline 0.1.0 diarsipkan sebagai `mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-0.1.0-release.apk`. Pemilik aplikasi menguji kamera, haptik, audio, share sheet, offline dan resume di perangkat. Catat model perangkat, OS, versi APK dan hasil per skenario. [Target pengujian perangkat](MOBILE-PRD.md#target-pengukuran-awal)

APK baseline mengaktifkan absensi, operasional, monitoring amalan dan ASA dengan konfigurasi staging yang sudah diperiksa. Pendaftaran, perubahan email dan laporan nonaktif pada baseline. APK ini memakai `id.halaqah.mobile.staging`, versi `0.1.0`, version code `2001`.

### APK staging ringkas untuk pemasangan langsung

Jalankan dari `mobile/`. Opsi Gradle mengompres pustaka native pada APK `stagingRelease`, dan `--split-debug-info` menyimpan simbol Dart di luar APK. Simpan direktori simbol bersama versi build untuk membaca stack trace. Android mengekstrak pustaka native saat pemasangan. Ukuran terpasang dan waktu pemasangan perlu diukur terpisah. Pengemasan produksi dan opsi App Bundle mengikuti konfigurasi dasar. [Pengemasan pustaka native Android](https://developer.android.com/reference/tools/gradle-api/9.3/com/android/build/api/variant/JniLibsApkPackaging) · [Pengukuran ukuran Flutter](https://docs.flutter.dev/perf/app-size)

```powershell
$env:HALAQAH_COMPACT_STAGING_APK = 'true'
try {
    flutter build apk --release --flavor staging --split-per-abi --target-platform android-arm64 --build-name=0.1.2 --build-number=4 --dart-define-from-file=staging.local --split-debug-info=build/symbols/staging-0.1.2-2004
} finally {
    Remove-Item Env:HALAQAH_COMPACT_STAGING_APK
}
```

**2 Desember 2026 WIB.** Kandidat ringkas memakai `id.halaqah.mobile.staging`, versi **0.1.2 (2004)**, ARM64 dan Android API 24 ke atas. Kedua build pembanding memakai source, versi, dan `staging.local` yang sama. Flag tetap mengikuti konfigurasi lokal, termasuk `ALLOW_ATTENDANCE_WRITES=false`, `ALLOW_SIGNUP=false`, dan `ALLOW_EMAIL_CHANGE=false`. [APK staging ringkas](../mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-0.1.2-lite.apk)

| Build staging ARM64 | File APK | Estimasi unduhan `apkanalyzer` |
|---|---:|---:|
| Sprint 08, pengemasan standar | 29.095.869 B | 14.311.009 B |
| Sprint 08, pengemasan ringkas dan simbol terpisah | **14.188.249 B** | **13.647.851 B** |

Ukuran file turun **51,2%** dan estimasi unduhan turun **4,6%**. `libapp.so` sebelum kompresi turun dari 8.848.344 ke 7.537.624 B. Sebanyak 13 entri pustaka native, model scanner dan font laporan lolos perbandingan hash payload. Manifest mengaktifkan ekstraksi native. `zipalign` dan tanda tangan APK v2 lulus, dengan sertifikat yang sama seperti kandidat 0.1.1. SHA-256 APK `4F75CC248ACF081D7F82AAC79614E448D3D3E45181D109DBE96F8870FE0F1F9E`.

`flutter analyze` lulus. Satu tes Realtime berbasis waktu gagal ketika suite berjalan bersamaan dengan Gradle. Uji ulang serial menghasilkan **63 lulus, 5 dilewati**. Graphify diperbarui pada scope tersanitasi sebelum dan sesudah perubahan Gradle tanpa perubahan topologi graf. Pemasangan, waktu startup, dan pemindaian kamera perangkat belum diukur.

## 6. Verifikasi optimasi lokal

- Pembacaan absensi menggabungkan event Realtime selama satu pembacaan berlangsung. Fixture 30 event menghasilkan satu pembacaan susulan dan tetap menampilkan sesi yang telah ditutup. Daftar membuat widget baris saat dibutuhkan. Preview kamera tetap berjalan saat aplikasi memeriksa QR dan berhenti ketika konfirmasi tampil atau aplikasi masuk latar belakang.
- Cache konten publik Qur’an dipakai langsung selama 24 jam. Setelah kedaluwarsa, aplikasi mencoba refresh dan tetap dapat membaca cache jika koneksi gagal. Fixture membuka surat kedua kali tanpa request tambahan.
- Dua font laporan memakai instans statis dari font variabel bawaan pada bobot 400 dan lebar 100. Pemetaan Unicode dan urutan glyph dipertahankan. Ukuran kedua aset turun dari 2.893.772 ke 840.496 byte. Verifikasi ulang menghasilkan PDF 40 halaman dan XLSX 1.000 baris, termasuk nama Latin dan Arab.
- Build web, analyzer Flutter, 53 tes Flutter, tiga tes integrasi lintas web–Flutter, dan replay 23 migrasi lulus. Hasil ini mengukur perilaku lokal. Latensi startup, frame time dan pemindaian kamera tetap diukur di perangkat.

| APK ARM64 | File APK | Estimasi unduhan |
|---|---:|---:|
| Staging profile sebelumnya | 56.944.280 B | 27.649.139 B |
| Release dari commit `13de727` dengan konfigurasi sintetis dan flag bawaan | 29.641.357 B | 15.295.411 B |
| Release staging setelah optimasi dengan empat flag uji aktif | **28.571.065 B** | **14.084.612 B** |

Estimasi diukur dengan `apkanalyzer apk download-size`. Ukuran distribusi Play mengikuti App Bundle dan perangkat tujuan. `apksigner verify` lulus, dan model scanner bawaan tetap ada di APK. SHA-256 kandidat `9CBF9CBFCC6A8D980DEA8D1777FC1DA86736F045E4268E39AE1DFC73B7BC6711`. [Panduan pengukuran Flutter](https://docs.flutter.dev/perf/app-size) · [Dokumentasi scanner](https://pub.dev/packages/mobile_scanner/versions/7.5.0)

## Bukti dan tindak lanjut

### Bukti staging · 1 Desember 2026

| Item | Nilai |
|---|---|
| Revisi | `0fca79f` + perubahan Sprint 05–08 yang menyertai dokumen ini |
| Project Ref | `svuncbjrchcqjxelvgpp` (`halaqah-prototype`), terpisah dari proyek web lama `wyspiveirsbvvbhajglc` |
| Riwayat migrasi | 23/23 applied (18 baseline + 4 penguatan + 1 perbaikan dari uji ini) |
| Build web | `npm run build` dengan env staging, lulus |
| Flutter | `dart format` tanpa perubahan, `flutter analyze` bersih, `flutter test` 52 lulus dan 3 dilewati |
| APK | [ARM64 staging profile](../mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-profile.apk) |
| Fixture | 10 akun sintetis `@uji.staging.test`; password disimpan di kanal privat; data uji dihapus setelah pemeriksaan |

Skenario §4 dijalankan lewat Data API memakai publishable key dan sesi setiap peran. Management API hanya dipakai untuk menyiapkan fixture dan membaca katalog. Hasil akhir: **83/83 pemeriksaan lulus**.

| Skenario | Hasil |
|---|---|
| Login dan status | Lulus. NIM→email, shell sesuai peran, akun pending menunggu, persetujuan Super Admin, akun nonaktif tanpa sesi/QR, akses lintas role ditolak. |
| Akun dan grup | Lulus. Murabbi A hanya menugaskan ke grup A, eskalasi role ditolak, `set_group_mentor` dengan expected basi mempertahankan penugasan, Murabbi ganda `23505`, grup bersesi tidak dapat dihapus, grup beranggota terhapus dengan detach. |
| Absensi | Lulus. Dua klien menghasilkan satu entri, QR grup lain/peserta nonaktif ditolak, konfirmasi setelah sesi ditutup ditolak, riwayat tetap terbaca setelah pindah grup. |
| Privasi amalan | Lulus. Murabbi A/B hanya membaca grupnya, Super Admin membaca dua grup, anggota hanya miliknya. Draf lintas hari diverifikasi lokal, bukan staging. |
| ASA dan kerahasiaan | Lulus. Kehadiran **50** dan amalan **85**, Posttest 70 bertahan saat hitung ulang, anggota hanya melihat dua skor lewat view, kedua overload dan ranking menolak anggota, Murabbi lain, staf nonaktif, dan anon. |
| Periode ASA | Lulus. Periode kosong gagal `22023`, hanya satu periode aktif, perpindahan periode menyisakan satu aktif. |
| Email | Lulus. Sebelum konfirmasi NIM memakai email lama; setelah konfirmasi profil dan login memakai email baru. Redirect `id.halaqah.mobile.staging://auth-callback` terdaftar, deep link belum diuji di perangkat. |
| Laporan dan Realtime | Parsial. Publikasi `sessions`, `attendances`, `daily_worship_logs` terverifikasi dan tidak ada tabel publik tanpa RLS. Paritas filter web↔Flutter, isi XLSX/PDF, dan reconnect Realtime belum diuji di staging. |

Flag yang dapat diaktifkan untuk build uji: `ALLOW_ATTENDANCE_WRITES`, `ALLOW_OPERATIONS_WRITES`, `ALLOW_WORSHIP_MONITORING`, `ALLOW_ASA_ACCESS`, dan `ALLOW_REPORTS`. `ALLOW_SIGNUP` dan `ALLOW_EMAIL_CHANGE` menunggu uji alur email/deep link.

**Temuan dan perbaikan.** Penggantian Murabbi dan hapus grup beranggota gagal `42P01` karena trigger `sync_murabbi_group()` (SECURITY DEFINER) memakai `groups` tanpa skema saat dipanggil dari RPC yang `SET search_path = ''`. Sebelum perbaikan, 4 dari 83 pemeriksaan gagal; setelah migrasi `20261201100000`, seluruh pemeriksaan lulus. Catatan kontrak: jangan memakai `update(...).select()` tanpa daftar kolom pada `profiles`, karena representasi penuh meminta SELECT `qr_token` yang memang dicabut. Klien web dan Flutter memakai `.select('id')`.

## Kontras dan batas komponen pada 0.1.6

- APK `mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-0.1.6-contrast.apk` (2008), 15.237.192 B, Android ARM64 API 24 ke atas. ZIP alignment dan tanda tangan v2 lulus, dengan sertifikat yang sama seperti versi 0.1.5. SHA-256 `E2B12796BDF0590A74F6D7669F9711D11C3ED0615C003E343612EDD6FE2A1820`.
- Latar hijau lembut memisahkan kartu putih. Kartu, kolom input, dialog, panel **Lainnya**, header, dan navigasi bawah diberi garis tepi yang lebih jelas. Aksi cepat dan tab aktif menggunakan bidang hijau muda dengan garis tepi.
- Screenshot fixture Flutter ada di `mobile/build/ui-screenshots-contrast/`. Alur anggota diperiksa pada lebar 320 dan 360 dp serta teks 150% pada 320 dp.
- Analyzer bersih dan 73 tes Flutter lulus. Lima tes integrasi memerlukan konfigurasi fixture. Snapshot Graphify lokal tersedia di `graphify-out/2026-12-02-flutter-contrast-ui/`.

## Pemeriksaan layout ponsel kecil pada 0.1.5

- APK `mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-0.1.5-compact.apk` (2007), 15.239.540 B, Android ARM64 API 24 ke atas. Tanda tangan v2 dan ZIP alignment lulus, sertifikat cocok dengan versi 0.1.4. SHA-256 `49389F289D98CD84A6301CCB138D90E4BE26A24677E306AB49E4916C9FC884B3`.
- Pada 320 dp, navigasi menampilkan tab utama dan **Lainnya**. Menu **Lainnya** menampilkan tab sekunder sebagai daftar. Lebar navigasi dihitung ulang saat ukuran teks berubah.
- Form login memakai padding lebih kecil di bawah 360 dp. Tombol utama Hafalan ditumpuk dan aksi cepat beralih ke satu kolom ketika ruang tidak cukup untuk dua kolom.
- Screenshot Flutter dengan data sintetis ada di `mobile/build/ui-screenshots/`. Tes widget memeriksa login, QR Saya, pemilihan tab Hafalan, menu Lainnya, akses Profil, lebar 320 dan 360 dp, serta ukuran teks 150% pada 320 dp.
- Analyzer bersih. 73 tes Flutter lulus dan 5 integrasi dilewati sesuai konfigurasi fixture. Snapshot Graphify lokal berada di `graphify-out/2026-12-02-flutter-compact-ui/`.

## APK staging 0.1.4 dengan tampilan web

- Paket `mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-0.1.4-web.apk` menggunakan `id.halaqah.mobile.staging`, build 2006, Android ARM64 dengan minimum API 24. Ukuran 15.236.996 B, estimasi unduhan 14.658.581 B. Pemeriksaan ZIP alignment dan tanda tangan v2 lulus. Sertifikat cocok dengan kandidat staging 0.1.3. SHA-256 `D38E7B851D2D26FE783248A776F40E7A4D43999428F7207EFE903DDED2B037E6`.
- Saat masuk, anggota membuka **QR Saya**, Murabbi membuka **Sesi Liqa**, dan Super Admin membuka **Dashboard**. Navigasi bawah mengikuti role. Di profil anggota tersedia **Riwayat Kehadiran** dan **Hasil ASA**. Di layar akun Super Admin tersedia tombol **Buat Akun**.
- Warna, tipografi, dan logo berasal dari web. Logo tampil di layar masuk, ikon launcher dan splash Android. Pergantian halaman menggunakan fade dan pergeseran pendek. Notifikasi aksi yang diperbarui meluncur dari atas. Animasi mengikuti preferensi perangkat.
- Buka **Tahfidz → Pengaturan Tahfidz** dari akun Super Admin untuk memilih grup pilot. Untuk menguji alur anggota, aktifkan fitur pada grup sintetis yang dipilih, masuk ulang dengan anggota aktif dari grup tersebut, lalu buka tab **Hafalan**. Kandidat APK menggunakan Supabase staging. Pengaturan pilot dikendalikan dari server.
- Graphify scope source menghasilkan 3.009 simpul dan 3.948 hubungan. Query menemukan komponen navigasi, transisi, notifikasi, dan kartu target serta hubungannya dengan provider dan halaman yang sudah ada. Snapshot lokal berada di `graphify-out/2026-12-02-flutter-web-ui-verified/`.
- Build web dan analyzer Flutter lulus. Suite Flutter mencatat 72 lulus dan 5 tes integrasi dilewati karena konfigurasi fixture belum dipasang pada sesi tes tersebut. Tes widget memeriksa layar 320 dp, perpindahan tab, serta animasi dan tombol tutup notifikasi. Instalasi, gestur, dan kamera masih perlu diuji di perangkat fisik.

## Uji lanjutan staging

- Browser Chromium menjalankan web lokal terhadap Data API staging. Flutter menjalankan repository, snapshot, dan encoder rilis terhadap proyek staging dan fixture sintetis yang sama. Empat kasus lulus meliputi semua kelompok, satu kelompok, satu status, dan hasil kosong. Masing-masing menghasilkan 3/3, 2/2, 1/1, dan 0/0 sesi/check-in. Ekspor menghasilkan 4, 3, dan 1 baris data dengan satu baris pengganti untuk sesi kosong ketika semua status dipilih. Sel XLSX termasuk waktu bertipe tanggal cocok hingga detik. Isi PDF diperiksa melalui ekstraksi teks. Waktu mengikuti zona lokal klien.
- Web menerapkan kelompok dan status di server sebelum batas hasil, lalu mengunci hasil sesuai filter saat tombol **Cari** ditekan. Flutter menetapkan urutan ID secara eksplisit. Kedua format menyimpan atau menampilkan waktu sampai detik.
- Realtime staging lulus untuk `sessions` dengan JWT Super Admin sintetis. Setelah WebSocket ditutup, perubahan selama putus terbaca melalui snapshot PostgREST setelah subscribe ulang, lalu event baru kembali diterima. Uji ini berjalan dengan SDK Supabase JavaScript. Reconnect melalui siklus hidup aplikasi native masih perlu uji perangkat.
- **Buat Akun** lewat `admin-create-user` memakai Auth Admin API dengan `email_confirm: true` dan menghasilkan akun aktif tanpa pengiriman email. Tiga pembuatan akun berturut-turut lulus di staging. **Setujui Akun** lewat RPC `approve_user` mengubah status anggota menjadi aktif tanpa mengirim email. Uji staging lulus untuk dua profil pending. Profil yang emailnya masih belum terkonfirmasi tetap memerlukan konfirmasi untuk login. Semua fixture uji dihapus. [Supabase Admin Create User](https://supabase.com/docs/reference/javascript/auth-admin-createuser)
- Auth staging mengizinkan signup dan mewajibkan konfirmasi. Alamat sintetis ditolak dengan `email_address_invalid`. Permintaan signup PKCE ke inbox uji yang ditentukan pemilik ditolak dengan HTTP 429 `over_email_send_rate_limit`. Pengiriman dan pembukaan tautan belum terverifikasi. Ulangi setelah kuota staging tersedia dan mulai signup pada perangkat yang akan membuka tautan agar verifier PKCE tersedia. `ALLOW_SIGNUP` dan `ALLOW_EMAIL_CHANGE` tetap nonaktif. [Supabase Auth SMTP](https://supabase.com/docs/guides/auth/auth-smtp)
- APK staging 0.1.1 (2003) berukuran **30.864.821 B** dengan estimasi unduhan **15.095.578 B** dari `apkanalyzer`. Tanda tangan APK v2 lulus verifikasi. SHA-256 `38C51D66949C1E938E79ECD48E780B86DC796B55B3578F8AA8D1FD182CB675F7`.
- Jalankan `node mobile/tool/smoke_staging_report.mjs <supabase-cli> <playwright-core> <flutter> <python>` dari root repo dengan CLI Supabase yang sudah memiliki akses staging dan Python yang memuat `pypdf`. Gunakan `--reports-only` untuk paritas laporan, atau `--realtime-auth-only` dengan path CLI saja untuk memeriksa reconnect dan respons signup. Skrip membatasi target ke ref staging, membuat fixture sekali pakai dan menghapusnya setelah eksekusi.

- **Sudah lulus lokal** — replay 22 migrasi (sebelum migrasi perbaikan staging ditambahkan), 52 tes Flutter, 3 tes integrasi Flutter–web, analyzer dan build web. Smoke Chromium memeriksa skor ASA peserta, penyimpanan draf amalan saat pindah tanggal, serta ekspor sintetis 1.000 baris. [Bukti ekspor dan build lokal](SPRINT-05-08-VERIFICATION.md)
- **Catat saat staging** — revisi aplikasi/web, Project Ref, versi migrasi, role uji, langkah, respons yang diharapkan, respons aktual, dan referensi APK. Pakai ID skenario sintetis dalam tangkapan layar dan samarkan sesi atau pengenal akun.
- **Jika ada kegagalan** — hentikan aktivasi fitur yang terdampak dan simpan langkah reproduksi. Untuk drift riwayat migrasi, cocokkan skema dan riwayat sebelum mencoba ulang. Untuk kesiapan kanal beta, signing dan distribusi, lanjutkan melalui runbook setelah staging dan uji perangkat selesai. [Runbook rilis](RELEASE-RUNBOOK.md)
