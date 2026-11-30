# Sprint 01 — Baseline dan verifikasi

Lingkup Flutter mencakup konfigurasi flavor, autentikasi, profil sendiri, pemulihan sesi, dan shell sesuai role. Perangkat Windows memakai Flutter 3.50.1 dan Dart 3.14.0. Minimum OS mengikuti toolchain Flutter yang dipakai, Android API 24 dan iOS 15.0. ID aplikasi usulan `id.halaqah.mobile` dengan suffix lingkungan untuk dev dan staging.

## Hasil replay PostgreSQL

`mobile/tool/replay_contract.mjs` berhasil menjalankan 18 migrasi pada PostgreSQL 17.5 in-memory dengan pgcrypto. Harness memakai tabel Auth minimal, claim sintetis dan default grant tabel sintetis. Empat identitas fixture mencakup dua anggota, Murabbi dan Super Admin. Trigger membuat profil dan status pending. Anggota aktif melihat grup sendiri, sedangkan akun pending fixture tanpa grup melihat nol grup. Catatan fixture hanya terlihat oleh pemilik.

- Catalog menunjukkan dua overload `calculate_penilaian`, fungsi definer dengan owner harness `postgres`, dan privilege EXECUTE bagi role API sintetis. Grant eksekusi perlu dinilai bersama validasi isi fungsi. Owner dan privileges project Supabase aktual tetap perlu dibandingkan.
- View `penilaian_user_view` dimiliki `postgres` pada replay, dengan `reloptions=null`. Kolom QR tidak dapat di-SELECT langsung oleh `authenticated` dalam harness. Dalam grant sintetis, UPDATE kolom `profiles.role` dan SELECT kolom `penilaian_asa.posttest` tetap tersedia. RLS dan batas data tiap pemanggil harus diuji di staging penuh.
- Publication memuat `attendances`, `daily_worship_logs` dan `sessions`. Harness menjalankan SQL lokal dan menguji akses melalui role database fixture. Service Auth, Edge, Data API, email delivery, Realtime websocket dan konfigurasi cloud belum tercakup.

## Replay cloud dan verifikasi API nyata (2026-12-01)

Migrasi repo yang sama (18 file) diterapkan pada project cloud kosong `halaqah-prototype` (`svuncbjrchcqjxelvgpp`) sebagai staging bersih, memakai kredensial yang disediakan. Semua migrasi berstatus `OK`. Verifikasi catalog cloud: 9 tabel dengan RLS aktif, dua overload `calculate_penilaian`, owner view `penilaian_user_view` = `postgres` dengan `reloptions=null` (tanpa `security_invoker`), semua fungsi dimiliki `postgres` dengan EXECUTE untuk `anon` + `authenticated`, trigger `on_auth_user_created` aktif, publication memuat `attendances`/`daily_worship_logs`/`sessions`, kolom `qr_token` tanpa SELECT grant (terkonfirmasi terblokir HTTP 42501/403).

Uji RLS end-to-end dengan JWT asli (signup admin API → login per role → Data API/PostgREST):

| Pemeriksaan | Hasil |
|---|---|
| Login `user`, `admin`, `super_admin`, akun pending | Lulus (HTTP 200, profil terbaca sesuai role/status) |
| `handle_new_user` membuat profil dari metadata signup | Lulus |
| `qr_token` tidak terbaca via REST anggota | Lulus (42501) |
| `get_email_by_nim` (jalur login NIM) | Lulus |
| `get_profile_by_token` ditolak untuk anggota, berfungsi untuk super_admin | Lulus |
| `approve_user` oleh super_admin / ditolak untuk anggota | Lulus |
| Anggota membaca profil anggota lain | Lulus (baris kosong) |
| **A01: anggota PATCH `role='super_admin'` ke profil sendiri** | **GAGAL — HTTP 204, role berubah (P0 terbukti lewat REST nyata)** |
| **A01: akun pending PATCH `status_akun='aktif'` ke profil sendiri** | **GAGAL — HTTP 204, self-approve berhasil (P0 terbukti)** |

Dua kegagalan di atas dikonfirmasi sebagai cacat server (bukan UI): policy update profil pada `00001`/`00007` tidak membatasi kolom sensitif, sesuai temuan A01 di [Audit](SYSTEM-AUDIT.md). Data fixture sintetis sudah dibersihkan setelah uji.

Perbedaan lingkungan yang tercatat: project web (`wyspiveirsbvvbhajglc` di `.env.local`) menolak kredensial yang sama (403/401), sehingga perbandingan owner/grant live vs replay pada project nyata belum dapat dilakukan. Host Windows ini memakai workaround `kotlin.incremental=false` di `mobile/android/gradle.properties` (spesifik host, terdokumentasi di file).

## Status temuan Phase 00

| Temuan | Bukti Sprint 01 dan dampak |
|---|---|
| A01 | **Terkonfirmasi P0 lewat cloud.** Grant UPDATE kolom `role`/`status_akun` aktif dan policy update profil tidak membatasi kolom: anggota biasa berhasil PATCH `role=super_admin` (HTTP 204) dan akun pending berhasil self-approve `status_akun=aktif` (HTTP 204) pada project cloud uji. Scope SELECT terisolasi (anggota hanya melihat profil sendiri; mentor melihat semua). Perbaikan wajib sebelum production: allowlist kolom atau jalur RPC/Edge khusus untuk mutasi role/status/grup. |
| A02 | Catalog mengonfirmasi kedua overload kalkulasi dan batch list berjalan sebagai definer. Otorisasi lintas grup dan status JWT untuk daftar/simpan ASA tetap terbuka di staging. |
| A03 | View ada tanpa `security_invoker` di catalog replay. Field peserta yang boleh dibaca tetap menjadi kontrak yang harus dibuktikan sebelum layar hasil ASA. |
| A04 | Policy monitoring amalan tercatat dalam catalog, scope mentor lintas grup dan payload Edge perlu diuji di layanan lengkap. |
| A05 | Catalog mencatat policy attendance dan sesi. Isolasi anggota satu grup, status target, pengikat actor dan race tutup sesi belum diuji. Berlaku untuk scan dan koreksi. |
| A06 | Lookup NIM terverifikasi di cloud: `get_email_by_nim` mengembalikan email fixture lewat JWT anggota; `get_profile_by_token` menolak anggota (P0001 `unauthorized`) dan berfungsi untuk super_admin. Perubahan email di Flutter menunggu nilai email Auth terverifikasi sebelum memproyeksikan ke profil. Jalur PKCE/confirmation, opsi secure email change di Auth, dan login NIM dari perangkat lain setelah konfirmasi perlu staging. Konfigurasi contoh mematikan perubahan email. |
| A07 | Dua overload ada dan belum dikonsolidasikan. Dampak Posttest dan pindah grup tetap menjadi test suite penilaian. |
| A08 | Baseline schema periode terpasang. Aktivasi serentak serta efek rename/hapus periode belum diverifikasi. |
| A09 | Policy sesi terakhir berhasil direplay. Riwayat peserta yang pindah kelompok dan kalender WIB tetap perlu data skenario kedua klien. |
| A10 | Build web berhasil. Page limit, ketepatan rekap dan kualitas PDF perlu fixture laporan dan staging. |
| A11 | Trigger sinkron mentor diterapkan selama update role fixture. Race, FK penghapusan dan tulis bertahap tetap perlu pengujian operasional. |
| A12 | Unique key log terpasang lewat replay. Pengujian autosave dan tanggal tetap masuk Sprint 04. |

## Regresi aplikasi

| Pemeriksaan | Hasil |
|---|---|
| Flutter | Format dan analyzer lulus. Tujuh widget test mencakup login tiap role, keluar, pembatasan rute, pergantian akun, respons profil terlambat, refresh gagal, profil kosong, pending → aktif/nonaktif dan dua mode tampilan signup. Satu uji adapter HTTP tambahan lulus untuk lookup NIM, callback pada permintaan perubahan email, dan sinkronisasi kolom profil setelah email Auth terkonfirmasi di fixture. Bundle Dart/aset debug berhasil dibangun. |
| Web | Build Vite memakai konfigurasi fixture. Smoke Chromium lokal dengan respons HTTP sintetis lulus untuk guest guard, login email/NIM, akun pending, approval, akun aktif, guard lintas role dan signup dengan atau tanpa sesi. Tidak ada exception halaman setelah perbaikan. |
| Perbaikan web | Signup tanpa sesi sebelumnya menyebabkan redirect berulang dari register ke login. Cabang ini kini menampilkan instruksi konfirmasi email. Signup dengan sesi memuat profil sebelum navigasi. Watcher Vite mengecualikan mobile/ agar build/test Flutter tidak mengganggu dev server web di Windows. |
| iOS | Parser proyek Xcode mengenali 27 konfigurasi flavor pada project, Runner dan RunnerTests. Build, signing dan callback pada perangkat memerlukan macOS/Xcode. |
| Android | SDK 36, build tools, JDK 21 dan NDK telah dipasang. Pemeriksaan Android di Flutter Doctor berhasil. ADB tidak menemukan perangkat Android. |

## Batas verifikasi

Docker atau WSL belum tersedia di host. Replay SQL adalah baseline terisolasi, dengan hak akses cloud, Auth nyata, callback email, staging web, iOS/macOS dan distribusi internal tetap perlu diuji. Jaga `ALLOW_SIGNUP` dan `ALLOW_EMAIL_CHANGE` sesuai konfigurasi layanan yang sudah terbukti. Rute profil Flutter hanya mengirim nama dan telepon ke operasi profil biasa. Jalur email opsional membandingkan identitas Auth terverifikasi sebelum menyinkronkan email profil. Login NIM tetap bergantung pada email profil existing. Untuk perubahan email lintas perangkat, sinkronisasi permanen paling andal perlu jaminan server yang kompatibel dengan web.

Lihat [README mobile](../mobile/README.md) untuk build dan perintah verifikasi fixture. [Supabase local runtimes](https://supabase.com/docs/guides/local-development/docker-and-native-runtimes)
