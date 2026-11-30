# Sprint 02 — QR, sesi, dan kehadiran

## Perilaku yang tersedia

- Anggota membuka kartu dari Beranda. QR menyandikan payload teks yang dipakai web melalui `get_my_qr_token`. Kartu menampilkan area putih di sekeliling matriks, nama dan kelompok. “Bagikan atau simpan PNG” membuka lembar berbagi native. Token hanya diambil dari RPC.
- Murabbi membuka sesi kelompok dari Beranda, lalu menuju Scan Absen. Kamera diminta saat pengguna memilih “Mulai kamera”. Senter mengikuti dukungan kamera, perangkat dapat berpindah kamera, dan pratinjau berhenti ketika aplikasi ke latar, sesi berubah, atau pengguna keluar. Haptik menyusul konfirmasi keberhasilan.
- Pemrosesan frame bersifat tunggal selama lookup/konfirmasi, dengan jeda singkat untuk payload terakhir yang tetap di depan kamera. Konfirmasi memiliki tiga status. Entri yang sudah ada dapat dikoreksi atau dihapus menggunakan pasangan sesi dan peserta. Kesalahan atau respons ambigu memicu pembacaan ulang pasangan tersebut sebelum pengguna dapat mencoba lagi.
- Ringkasan dan daftar sesi aktif menggunakan snapshot server. Event Realtime sesi dan attendance memicu pemuatan ulang sesuai kelompok atau sesi. Riwayat peserta dan mentor mempunyai halaman lanjutan. Riwayat mentor memberi rincian catatan pada sesi terpilih.
- UI menerapkan hasil UI UX Pro Max untuk layar scanner berkontras tinggi dan short feedback. Tema hijau/emas pada QR mengikuti [sistem desain mobile](UI-UX-SYSTEM.md).

## Batas kontrak Supabase

| Temuan | Hasil dan dampak |
|---|---|
| A01 | Klien memeriksa role, status dan kelompok aktor sebelum mutasi. Lookup peserta diteruskan melalui RPC disertai pengecekan keanggotaan. Scope UPDATE role/grup di backend tetap memerlukan hardening dan bukti staging. |
| A05 | Replay PostgreSQL memverifikasi satu sesi aktif per kelompok dan satu baris per pasangan sesi-peserta. DDL yang ada belum menjamin sesi terbuka, target aktif, dan `scanned_by` terikat ke caller saat insert dilakukan. Pengecekan tambahan klien dapat mengurangi kondisi gagal yang biasa, namun penutupan sesi yang bersamaan dengan insert harus ditangani secara atomik di server. Cabang baca attendance satu grup juga perlu pembuktian isolasi antaranggota. |
| A09 | Fixture anggota melihat satu attendance melalui join saat masih di kelompok. Setelah afiliasi dilepas, join memperlihatkan nol record. Riwayat lintas kelompok memerlukan kontrak read yang berwenang untuk pemilik. |

`ALLOW_ATTENDANCE_WRITES` default false agar tombol perubahan sesi/absen belum aktif terhadap backend tanpa verifikasi. Baca QR dan riwayat tetap berjalan sesuai policy yang terpasang. Untuk pengujian tulis, gunakan hanya lingkungan sintetis terisolasi. Sebelum dipakai dengan akun nyata, buktikan A01/A05/A09 di Supabase staging. Konfigurasi staging tersedia di mobile/staging.local dan diabaikan Git. Migrasi dan produksi tidak diubah.

Dependency Flutter yang dipakai adalah `mobile_scanner` untuk kamera dan deteksi, `qr_flutter` untuk merender kode, dan `share_plus` untuk lembar berbagi. Android mendaftarkan izin kamera dan tetap bisa diinstal pada perangkat tanpa kamera. iOS menyediakan uraian penggunaan kamera dalam Info.plist. [mobile_scanner](https://pub.dev/packages/mobile_scanner) · [qr_flutter](https://pub.dev/packages/qr_flutter) · [share_plus](https://pub.dev/packages/share_plus)

## Hasil pengujian

- Flutter analyze dan 14 tes lulus. Fixture mencakup 30 konfirmasi berurutan, frame berulang, dua controller yang mencoba mencatat peserta sama, sesi ditutup sebelum konfirmasi, status dari snapshot setelah timeout, koreksi/hapus, dan perubahan sesi dari event.
- Decoder independen membaca QR dari encoder web dan PNG kartu yang dirender Flutter dengan payload sintetis mentah yang identik. Kedua gambar diuji sebagai file.
- Build web Vite dengan konfigurasi fixture lulus. APK Android debug flavor staging berhasil dibangun dengan application ID id.halaqah.mobile.staging, min SDK 24 dan target 36. APK memakai endpoint sintetis dan mutasi dinonaktifkan.
- Uji 30 pemindaian lewat kamera fisik, switch kamera, senter, background, lembar berbagi OS, serta interaksi dua perangkat dengan Supabase penuh masih terbuka. Replay SQL dan fixture tidak mencakup perangkat, konfigurasi iOS runtime, maupun izin yang berlaku di project cloud.

## Pemeriksaan koneksi staging — 1 Desember 2026 WIB

- Auth health/settings dan Data API untuk profiles, groups, sessions, serta attendances merespons HTTP 200 dengan publishable key staging. Probe HEAD dengan hitungan eksak menunjukkan nol baris terlihat oleh role anonim pada keempat tabel. Endpoint Auth user mengembalikan HTTP 401 tanpa sesi.
- Probe hanya membaca metadata dan hitungan. Login akun sintetis, izin lintas role dan grup, race tutup sesi, serta pengujian perangkat belum diverifikasi. Mutasi absensi, perubahan email dan signup tetap nonaktif pada konfigurasi staging lokal.
- APK debug flavor staging dibangun ulang dan bundlenya diperiksa agar memuat konfigurasi staging yang diberikan. APK ini masih memerlukan pengujian pada perangkat.
