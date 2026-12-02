# Sprint 08 Tahfidz | Alur anggota Flutter

**2 Desember 2026 WIB.** Baseline `main` di `42bedb4` sudah memuat UI web Sprint 07. Flutter memakai RPC v1 Sprint 01–06 dari klien Supabase yang sama dengan autentikasi aplikasi. Tidak ada migrasi, perubahan enum role, perubahan penyimpanan sesi, atau dependency baru. [Kontrak database](DATABASE-CONTRACT.md) · [Alur web Sprint 07](SPRINT-07-VERIFICATION.md)

## Alur dan integrasi

- Beranda anggota menampilkan **Hafalan** sesuai capability server. `/anggota/hafalan` dan subrute target, latihan, setoran, simak, sesi serta riwayat berada pada allowlist anggota aktif. Tautan sesi memvalidasi UUID dan pemilik sesi diperiksa ulang lewat RPC. Role lain dialihkan sebelum melakukan panggilan Tahfidz. Histori tetap tersedia ketika server memberi `history_readable` saat fitur dimatikan.
- Target mendukung pilih juz dan tanggal, pratinjau batas Quran, penggantian eksplisit, arsip, bagian per surah, progres terverifikasi dan latihan per ayat. Saat kembali, posisi tersimpan memilih bagian target. Tombol Al-Qur’an membuka reader existing melalui rute anggota. Integrasi reader per ayat, audio, dan cache konten masuk Sprint 09.
- Setoran memakai rentang kanonis, penyimakan atau ujian, QR berumur pendek, dan kode manual. Penyimak dapat mengklaim melalui kamera atau kode. Sesi memuat ulang kedua konfirmasi sebelum mulai, kemudian mendukung hasil per ayat, skor ujian, penerimaan, sengketa, pengiriman koreksi, pembatalan, dan hasil akhir. Progres hanya mengikuti bukti yang disahkan server.
- Scanner hanya menerima namespace Tahfidz dan mengabaikan frame lanjutan setelah satu QR diterima. Kamera berhenti saat layar ditutup atau aplikasi masuk latar. Kode manual tersedia saat izin ditolak. QR disimpan dalam memori layar dan dibersihkan saat keluar, pause, atau status pairing selesai. Klien membaca status sesi setiap lima detik saat aktif dan saat resume. Riwayat dua perspektif memakai filter server dan mempertahankan presisi cursor dari fixture bersama.
- Controller menyimpan UUID permintaan per payload ketika hasil jaringan ambigu. Coba ulang dengan input yang sama memakai UUID yang sama. Konflik revisi memuat ulang snapshot. Pergantian pengguna atau kelompok membuang state halaman. UI memakai tema aplikasi, kontrol Material, label Indonesia, dan layout yang dapat digulir. UI UX Pro Max dipakai untuk panduan kontras, tombol, dan keterbacaan alur pemindaian.

## Verifikasi

| Pemeriksaan | Hasil |
|---|---|
| Replay `node mobile/tool/replay_contract.mjs <pglite> --clients` | Lulus **29 migrasi**, baseline role/absensi/ASA/grup dan suite Tahfidz. Adapter web aktual dimuat melalui Vite SSR, adapter Flutter menggunakan Supabase SDK ke bridge loopback. Kedua adapter memakai database lokal sekali pakai, profil sintetis, dan SQL role `authenticated`. |
| Web penyetor → Flutter penyimak | Lulus memakai QR Tahfidz hasil RPC web, klaim Flutter, serta konfirmasi web dan Flutter pada UUID sesi yang sama. |
| Flutter penyetor → web penyimak | Lulus memakai kode manual hasil RPC Flutter, klaim web, serta konfirmasi web dan Flutter yang kemudian terbaca di snapshot Flutter. |
| Widget Flutter | Guard mentor tanpa panggilan Tahfidz, histori saat flag off dengan cursor fixture bersama, retry klaim dengan UUID yang sama, dan pembukaan sesi setelah sukses. Uji Quran numerik mencakup juz tidak berurutan dan ordinal ayat terakhir. |
| Toolchain Flutter 3.50.1 / Dart 3.14.0 | `dart format` dan `flutter analyze --no-pub` lulus. Suite reguler **63 lulus, 5 dilewati**. Tes lintas klien termasuk yang dilewati pada suite reguler dan lulus saat dijalankan lewat replay khusus. |
| Build Android | `flutter build apk --debug --no-pub --flavor dev` lulus dengan konfigurasi backend lokal sintetis. Artefak `mobile/build/app/outputs/flutter-apk/app-dev-debug.apk` dibuat untuk konfigurasi dev. |
| Build web | `npm run build` lulus. |

Uji lintas klien lokal mencakup adapter, serialisasi RPC, logika SQL, dan persistensi status. Uji kamera fisik serta pengujian UI web dan Flutter secara bersamaan di staging masih terbuka.

## Supabase staging

**2 Desember 2026 WIB.** Dry run pada `svuncbjrchcqjxelvgpp` menghasilkan **0 migrasi tertunda**. Sprint 08 memakai RPC yang sudah dipasang pada Sprint 01–06.

- Adapter Flutter lulus pengujian langsung terhadap Supabase Auth dan Data API staging. Login nyata memakai tiga akun sintetis dengan status aktif, pending, dan nonaktif. Pengguna anonim ditolak. Akun pending/nonaktif ditolak saat membaca histori. Akun aktif menerima dashboard dan histori kosong, ditolak saat membaca tabel sesi langsung, dan menerima `FEATURE_DISABLED` saat mencoba membuat target dengan flag off.
- Smoke SQL dengan claim role sintetis mengulang pairing, konfirmasi, penilaian, kedua perspektif histori, void, dan ujian. Aktivasi fixture hanya terjadi di dalam transaksi yang diakhiri `ROLLBACK`.
- Ketiga akun Auth dan profil fixture telah dihapus dan diverifikasi berjumlah nol. Pemeriksaan katalog menunjukkan **23 tabel dengan RLS**, tanpa grant baca/tulis langsung untuk client. Flag Tahfidz, pairing, ujian, dan lintas grup tetap off dengan `pilot_only=true` dan **0 grup pilot**.

## Graphify

Graphify 0.9.32 diperbarui sebelum dan sesudah perubahan pada workspace sementara yang hanya menerima source dari allowlist. Manifest bertambah dari **186 ke 200 file**, graf dari **2.425 ke 2.697 simpul** dan **3.069 ke 3.479 edge**, serta komunitas dari **167 ke 177**. Tidak ada jalur baseline yang hilang. Query `TahfidzRoute SupabaseTahfidzRepository TahfidzController TahfidzSessionPage TahfidzScanner` menemukan lapisan rute, state, adapter, layar sesi dan kamera. Pembacaan source mengonfirmasi bahwa pemindai mengambil paket kamera yang sudah dipakai absensi, sementara parser dan RPC keduanya terpisah. Snapshot lokal ada di `graphify-out/2026-12-02-sprint-08-before/` dan `graphify-out/2026-12-02-sprint-08-verified/`.
