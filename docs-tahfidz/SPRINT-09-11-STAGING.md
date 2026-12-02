# Sprint 09–11 Tahfidz | Handoff staging

**2 Desember 2026 WIB.** Supabase staging `svuncbjrchcqjxelvgpp` memuat 31 migrasi lokal, termasuk migration monitoring `20261202150000` dan pengaturan/laporan `20261202160000`. Dry run sesudah upgrade menunjukkan nol migrasi tertunda. [Kontrak Tahfidz](DATABASE-CONTRACT.md)

[APK uji staging 0.1.3](../mobile/build/app/outputs/flutter-apk/app-arm64-v8a-staging-0.1.3-uji.apk) memakai build **2005**, ARM64, Android API 24 ke atas, dan `ALLOW_OPERATIONS_WRITES=true`. Ukuran file **15.007.041 B** dan estimasi unduhan **14.431.982 B**. `zipalign` dan tanda tangan v2 lulus. Sertifikat cocok dengan kandidat staging sebelumnya. SHA-256 `AF3ADA2DFD9BDCBD7F7D597949F3783633BF66276A60BED98ED8B2883E1580AB`.

## Jalur perangkat uji

1. Super Admin membuka **Operasional → Kelola Akun → Buat Akun**, memilih role **User**, lalu menempatkan anggota di kelompok uji. Akun yang dibuat lewat Edge Admin dapat langsung login.
2. Super Admin membuka **Monitoring Tahfidz → Pengaturan Tahfidz**, memilih grup pilot, lalu menyimpan **Aktifkan Tahfidz**, **Aktifkan pairing** dan **Batasi ke grup pilot**. Mode ujian dapat dibuka terpisah setelah rubrik dan penugasan siap. Pada web jalurnya `/monitoring-tahfidz/pengaturan`.
3. Anggota aktif pada grup pilot masuk melalui **Beranda → Hafalan** di Flutter atau **Hafalan** di web (`/tahfidz`). Anggota membuat target, memilih bagian, membuka latihan atau memulai sesi. Murabbi yang ditugaskan dapat membuka **Monitoring Tahfidz → Simak setoran**.
4. Super Admin dapat membuat PDF/XLSX dari filter monitoring. Pembatalan bukti memerlukan alasan dan revisi sesi. Server menghitung ulang proyeksi dan mencatat audit.

Keadaan staging setelah pengujian adalah **Tahfidz off, 0 grup pilot**, sesuai pilihan pemilik. UI anggota bergantung pada capability server. APK uji mengaktifkan `ALLOW_OPERATIONS_WRITES` agar Super Admin dapat memakai jalur provisioning. Konfigurasi registrasi publik dan perubahan email mengikuti staging lokal.

## Bukti

- **Reader.** Flutter menggunakan `QuranContent` dan cache publik existing. Web berbagi pemuat surat dari `useQuran`. Bagian target memakai batas ayat kanonis, termasuk Al-Baqarah 141/142 di perbatasan juz. Teks dapat disembunyikan, ayat dapat diputar berulang, dan posisi disimpan melalui RPC latihan. Bookmark reader tetap pada alurnya sendiri. Gagal memuat eQuran memberikan retry terpisah dari progres dan histori.
- **Monitoring.** Scope Murabbi mengikuti `profiles.group_id` dan `groups.murabbi_id` terkini. Perpindahan anggota atau Murabbi diuji dalam replay. Nama penyimak di luar scope disembunyikan. Catatan privat dan catatan yang dibagikan memiliki proyeksi terpisah. Semua 24 tabel Tahfidz memakai RLS dan tanpa grant tabel untuk client.
- **Admin dan laporan.** Operator dapat drill-down, mengatur pilot, menerbitkan rubrik, menugaskan penguji anggota, melihat audit, dan membatalkan bukti. Snapshot laporan memakai definisi agregat yang sama dengan monitoring. Proyeksi bersama menguji batas tanggal WIB, dua status final, nilai numerik, dan eksklusi komentar/token. Tidak ada perubahan grading ASA.
- **Staging hosted.** Smoke SQL lulus untuk akses antargrup, catatan, laporan, pilot dan pengulangan receipt. Uji Auth/Data API dengan JWT nyata membuktikan Super Admin membuat anggota aktif lewat Edge, anggota langsung login, dan capability, target dua juz serta halaman progres bekerja selama pilot sintetis diaktifkan. Pilot dan semua akun/grup fixture telah dibersihkan setelah uji.
- **UI dan regresi.** Smoke browser lokal lulus untuk teks Arab serta sembunyikan/tampilkan, redirect anggota dari pengaturan operator, pembukaan monitoring oleh operator, dan pengiriman pengaturan pilot. Build web dan `flutter analyze` lulus. Suite serial Flutter menghasilkan **66 lulus dan 5 dilewati**, termasuk batas juz, kegagalan eQuran dengan retry terpisah, fixture laporan WIB, histori flag off, dan retry klaim.
- **Graphify.** Scope code-only tersanitasi diperbarui sebelum reader dan sesudah implementasi. Dari 2.698 simpul / 3.479 edge, sprint reader menghasilkan 2.735 / 3.536 dan graf akhir 2.892 / 3.760. Query reader menelusuri `QuranContent`, `TahfidzRecitation` dan `loadQuranSurah`. Query staf menelusuri `tahfidz_staff_scope`, `tahfidz_monitor_v1` dan `tahfidz_report_v1` ke profil/grup live dan asesmen. [Audit awal](SPRINT-00-AUDIT.md)

Pengujian perangkat fisik mencakup pemindaian QR, audio, pemasangan APK, dan share sheet. Aplikasi web dalam checkout telah dibuild untuk verifikasi; deployment frontend staging merupakan langkah terpisah.
