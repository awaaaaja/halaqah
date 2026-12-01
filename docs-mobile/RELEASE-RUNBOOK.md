# Rilis Halaqah Mobile

## Paket dan konfigurasi

- Gunakan flavor `staging` untuk pengujian internal dan `prod` untuk distribusi. Android memakai `id.halaqah.mobile.staging` dan `id.halaqah.mobile`. Cocokkan Bundle ID iOS dan callback Auth dengan flavor yang dibangun. Daftarkan callback `id.halaqah.mobile://auth-callback` untuk produksi dan jalur staging tersendiri di proyek Supabase yang sesuai.
- Ambil konfigurasi URL dan publishable key dari konfigurasi build per lingkungan. Keystore Android dan rahasia signing masuk penyimpanan rahasia CI. Masukkan `HALAQAH_ANDROID_KEYSTORE`, `HALAQAH_ANDROID_STORE_PASSWORD`, `HALAQAH_ANDROID_KEY_ALIAS` dan `HALAQAH_ANDROID_KEY_PASSWORD`. Prod release memerlukan keystore produksi. Naikkan versi dan build number sebelum membuat kandidat baru.
- Android dari `mobile/` memakai `flutter build appbundle --release --flavor prod --dart-define-from-file=prod.local`. Untuk iOS, siapkan team, sertifikat, profil, entitlements, dan bundle ID di Xcode pada macOS, lalu gunakan `flutter build ipa --release --flavor prod --dart-define-from-file=prod.local`. Validasi tanda tangan kedua artefak dan uji paket yang diunggah ke kanal internal.
- Sediakan akun review sintetis dan instruksi role di kanal review privat. Metadata awal toko dapat memakai nama **Halaqah**, deskripsi **Kartu QR, kehadiran liqa, amalan harian, bacaan Qur’an, dan catatan pribadi**. Isi URL dukungan, kebijakan privasi, dan permintaan penghapusan akun dengan halaman yang benar-benar dioperasikan pengelola sebelum distribusi.
- Pernyataan privasi perlu mencakup pengenal akun, kelompok, kehadiran, nilai, amalan/catatan privat, eQuran untuk konten publik dan file ekspor lokal. Cocokkan penggunaan kamera untuk pemindaian QR dan pastikan izin dijelaskan sebelum prompt muncul. Periksa retention dan proses penghapusan dengan pengelola.

## Verifikasi kandidat

1. Replay migrasi bersih dan bandingkan grants, RLS, fungsi, publikasi serta kontrak web/mobile dengan staging. Pertahankan flag ASA, monitoring dan laporan di posisi awal sampai kontrol masing-masing terverifikasi. Uji kompatibilitas build lama dan baru dengan backend kandidat.
2. Uji login, role, resume, pending/nonaktif, kamera, audio, offline dan share sheet di Android fisik dan iPhone yang didukung. Ukur startup, pemindaian, scrolling dan ekspor dalam profile mode sesuai [PRD](MOBILE-PRD.md#target-pengukuran-awal). Catat ukuran distribusi per ABI/perangkat.
3. Uji Android internal track dan TestFlight dengan cohort terbatas. Jalankan juga smoke web untuk auth, scan, akun, amalan, nilai dan file. Redaksi pengenal pengguna, token, isi catatan, data amalan pribadi, dan nilai dari bukti serta telemetry.
4. Uji jalur dukungan dan penghapusan akun, cek tautan privasi, isi catatan versi dan instruksi akun review. Simpan artefak bertanda tangan, versi backend, flag dan hasil uji pada bukti kandidat.

## Aktivasi dan pemulihan

Mulai dari cohort internal lalu kelompok pilot yang disetujui. Pantau kegagalan login dan callback, sesi Realtime, scan/absen ganda atau hilang, kesalahan ekspor, crash dan selisih hasil terhadap web. Hentikan perluasan bila muncul indikasi kebocoran data, absensi hilang/ganda, atau pengguna berpindah ke role yang salah.

Saat fitur terganggu, arahkan operator ke web yang sudah lolos uji kompatibilitas. Flag build memerlukan build pengganti. Hentikan distribusi kandidat yang bermasalah dan siapkan versi yang kompatibel untuk kanal yang sama. Pulihkan kontrak backend lewat patch maju yang mempertahankan data dan uji kembali web/mobile pada fixture serta staging. Setelah rollout yang diotorisasi, ulangi smoke untuk login, QR, amalan, ASA dan ekspor yang aktif pada cohort pertama.
