# Serah terima Halaqah ke staging

**Status saat ini.** Kode dan pengujian lokal siap. Migrasi telah diterapkan ke Supabase staging `svuncbjrchcqjxelvgpp` dan skenario §4 lulus 83/83; rincian serta tindak lanjut ada di [bukti staging](#bukti-staging--1-desember-2026). APK staging ARM64 tersedia untuk uji login dengan fitur tulis dan akses sensitif dinonaktifkan. Uji perangkat fisik dilakukan oleh pemilik aplikasi. [APK staging ARM64](../mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-profile.apk)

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

Untuk staging yang sudah mengikuti baseline sebelumnya, dry-run menampilkan empat migrasi berikut, atau sisa migrasi dari daftar ini jika sebagian sudah diterapkan. Jika riwayat lokal dan staging berbeda, periksa selisih dan asalnya sebelum menjalankan push.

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

APK yang tersedia dipakai untuk smoke login dan navigasi. Verifikasi kontrak backend terlebih dulu dengan web atau Data API staging. Setelah pemeriksaan terkait lulus, aktifkan flag tersebut pada build uji staging untuk menjalankan alurnya di Flutter. Flag dibaca saat build sehingga perubahan memerlukan APK baru.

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
flutter build apk --profile --flavor staging --split-per-abi --target-platform android-arm64 --dart-define-from-file=staging.local
```

Hasil build berada di `mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-profile.apk`. Pemilik aplikasi menguji kamera, haptik, audio, share sheet, offline dan resume di perangkat. Catat model perangkat, OS, versi APK dan hasil per skenario. [Target pengujian perangkat](MOBILE-PRD.md#target-pengukuran-awal)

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

Flag yang dapat diaktifkan untuk build uji: `ALLOW_ATTENDANCE_WRITES`, `ALLOW_OPERATIONS_WRITES`, `ALLOW_WORSHIP_MONITORING`, `ALLOW_ASA_ACCESS`. `ALLOW_SIGNUP` dan `ALLOW_EMAIL_CHANGE` menunggu uji alur email/deep link. `ALLOW_REPORTS` menunggu paritas laporan.

**Temuan dan perbaikan.** Penggantian Murabbi dan hapus grup beranggota gagal `42P01` karena trigger `sync_murabbi_group()` (SECURITY DEFINER) memakai `groups` tanpa skema saat dipanggil dari RPC yang `SET search_path = ''`. Sebelum perbaikan, 4 dari 83 pemeriksaan gagal; setelah migrasi `20261201100000`, seluruh pemeriksaan lulus. Catatan kontrak: jangan memakai `update(...).select()` tanpa daftar kolom pada `profiles`, karena representasi penuh meminta SELECT `qr_token` yang memang dicabut. Klien web dan Flutter memakai `.select('id')`.

Tindak lanjut: paritas laporan web↔Flutter dan reconnect, uji kamera/audio/share sheet di perangkat, alur pendaftaran dan deep link email, lalu aktivasi flag terkait.

- **Sudah lulus lokal** — replay 22 migrasi (sebelum migrasi perbaikan staging ditambahkan), 52 tes Flutter, 3 tes integrasi Flutter–web, analyzer dan build web. Smoke Chromium memeriksa skor ASA peserta, penyimpanan draf amalan saat pindah tanggal, serta ekspor sintetis 1.000 baris. [Bukti ekspor dan build lokal](SPRINT-05-08-VERIFICATION.md)
- **Catat saat staging** — revisi aplikasi/web, Project Ref, versi migrasi, role uji, langkah, respons yang diharapkan, respons aktual, dan referensi APK. Pakai ID skenario sintetis dalam tangkapan layar dan samarkan sesi atau pengenal akun.
- **Jika ada kegagalan** — hentikan aktivasi fitur yang terdampak dan simpan langkah reproduksi. Untuk drift riwayat migrasi, cocokkan skema dan riwayat sebelum mencoba ulang. Untuk kesiapan kanal beta, signing dan distribusi, lanjutkan melalui runbook setelah staging dan uji perangkat selesai. [Runbook rilis](RELEASE-RUNBOOK.md)
