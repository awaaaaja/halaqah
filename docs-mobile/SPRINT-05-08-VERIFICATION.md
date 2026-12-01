# Verifikasi Sprint 05–08

Dokumen ini merekam hasil sebelum migrasi penguatan diterapkan. Untuk kontrak dan hasil verifikasi lokal terbaru, gunakan [serah terima staging](STAGING-HANDOFF.md).

## Sprint 05 · ASA

- Dart, Vue dan replay Postgres memakai [fixture yang sama](../mobile/tool/asa_fixture.json). Dua sesi pada tanggal yang sama menghasilkan kehadiran 50 dan log 35 serta 24,5 menghasilkan amalan 85. Ambang grade 69,99/70, 79,99/80 dan 89,99/90 cocok dengan web. Fixture juga membuktikan Posttest 81 bertahan ketika RPC diberi nilai impor yang sudah dimuat.
- Flutter memeriksa periode aktif dan revisi, menolak periode tanpa tanggal, dan menampilkan langkah pemulihan untuk periode kosong atau ganda. Batch menunjukkan field yang dihitung serta field yang dipertahankan. Anggota memakai proyeksi dua skor otomatis dengan nilai `0` dan `NULL` terpisah. Tes memeriksa scope permintaan dan penolakan role di klien.
- Replay membuktikan tiga celah pada baseline. SQL menerima array tanggal kosong dan menulis 0. Setelah pindah grup, sesi grup lama masih memengaruhi pembilang. Database lokal juga menerima lebih dari satu periode aktif. Simulasi grant mencatat kolom Posttest dapat dibaca role `authenticated` dan view belum `security_invoker`. Katalog merekam kedua overload kalkulasi dan RPC ranking.
- M11–M12 memerlukan perbaikan A02/A03/A07/A08 dan uji staging dengan pengguna sintetis. Terapkan validasi actor dan target pada setiap jalur server, tetapkan lingkup sesi setelah pindah grup, pertahankan nilai impor secara atomik, dan pulihkan konfigurasi periode lama. Verifikasi akses sah web/mobile dan penolakan role di tabel, view, serta RPC sebelum mengaktifkan `ALLOW_ASA_ACCESS`. Celah baca yang ada pada schema bersama tidak hilang karena flag aplikasi.

## Sprint 06 · Laporan

- Pratinjau, statistik dan ekspor absensi memakai snapshot yang sama setelah data diterima. Filter status menyesuaikan denominator dan menyertakan sesi kosong hanya jika semua status dipilih. XLSX mempertahankan NIM sebagai teks dengan nol awal dan waktu sebagai tipe tanggal/waktu. PDF dan XLSX memuat konteks filter. Snapshot dibatasi 5.000 baris. Pengambilan banyak halaman REST memerlukan kontrak snapshot server jika harus konsisten terhadap mutasi serentak selama pengambilan.
- PDF ringkasan amalan dipicu dari monitoring kelompok dan bulan. PDF detail memakai hasil bulan yang sedang dibuka. Laporan ASA mengikuti role mentor dan pengelola. Pemeriksaan scope dan akun dilakukan sebelum share.
- Kasus laporan lokal mencakup 1.000 baris, sesi tanpa catatan absen, header, filter, waktu, file sementara setelah berhasil/gagal, dan pembatalan sebelum berbagi. Pembaca independen mengonfirmasi 1.000 baris di XLSX dan 40 halaman di PDF dengan semua baris. Pada satu pengukuran Windows, XLSX 47.849 B dibuat dalam 4,86 detik dan PDF 129.374 B dalam 4,85 detik. Pengukuran ini memakai test runner host. Target perangkat tetap membutuhkan pengukuran dalam profile mode. [Halaman pertama](evidence/sprint06-laporan-halaman-awal.png) · [Halaman terakhir](evidence/sprint06-laporan-halaman-akhir.png).
- PDF memakai Noto Sans dengan fallback Noto Sans Arabic yang dibundel agar ekspor bisa dibuat tanpa mengunduh font. XLSX mempertahankan nilai penuh. PDF membatasi isi sel yang sangat panjang agar baris tetap muat. [Lisensi Noto Sans](../mobile/assets/report_fonts/OFL-NotoSans.txt) · [Lisensi Noto Sans Arabic](../mobile/assets/report_fonts/OFL-NotoSansArabic.txt).
- Laporan/monitoring staging, ekspor pembanding web dengan data yang sama, dan share sheet fisik masih perlu diuji untuk M08/M13.

## Sprint 07 · Pengujian dan beta

- Analyzer Flutter bersih. Suite utama lulus 52 tes. Tiga tes operasional lulus di fase yang sesuai, dengan Chromium melihat hasil assignment Flutter kemudian Flutter membaca hasil assignment web pada fixture yang sama. Uji widget ekspor mencakup lebar 320 dp, skala teks 200% dan pengurangan animasi. Replay lokal menggunakan semua 18 migrasi repo.
- Pengujian staging membutuhkan fixture yang punya anggota, mentor dan operator aktif, periode/sesi sintetis serta pemetaan ke [matriks kontrak](SUPABASE-CONTRACT.md#6-matriks-verifikasi-staging). Kamera, audio, aksesibilitas dengan pembaca layar, profile mode di perangkat, dan kanal beta masih perlu diverifikasi. APK lokal memakai konfigurasi fixture.
- Build Android staging profile berhasil untuk paket `id.halaqah.mobile.staging`. [APK multi-ABI](../mobile/build/app/outputs/flutter-apk/app-staging-profile.apk) sekitar 100 MiB, versi `0.1.0` dan code `1`. [APK ARM64](../mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-profile.apk) sekitar 43,5 MiB, dengan code `2001` dari Flutter split-per-ABI. `apkanalyzer` mengestimasi unduhan ARM64 sebesar 27.633.665 B. Ukuran unduhan toko dan performa di perangkat tetap perlu diukur dari paket distribusi.

## Sprint 08 · Rilis

- Release produksi Android memakai signing dari CI. Uji Gradle membuktikan `preProdReleaseBuild` berhenti ketika konfigurasi keystore kosong. Lihat [runbook rilis](RELEASE-RUNBOOK.md) untuk versi, konfigurasi, paket, smoke, metadata, aktivasi cohort dan pemulihan.
- Kandidat produksi memerlukan signing Android/iOS nyata, hasil uji perangkat, kontrak staging lulus, URL privasi/dukungan yang sudah diterbitkan, dan akses distribusi internal. Rollout dilakukan setelah kandidat dan backend siap.

## Reproduksi lokal

```sh
cd mobile
flutter analyze
flutter test
flutter test --dart-define=REPORT_FIXTURE_DIR=<direktori-output> test/report_test.dart
node tool/replay_contract.mjs <direktori-pglite>
node tool/replay_study.mjs <direktori-pglite>
```
