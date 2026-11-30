# Sprint 03 — Operasional Murabbi dan Super Admin

Murabbi menerima daftar anggota aktif di grupnya dan daftar kandidat aktif yang belum berkelompok. Super Admin menerima daftar akun, approval, direktori Murabbi, administrasi kelompok, serta ringkasan sesi aktif dan detail kehadiran dari model Sprint 02. Daftar menggunakan proyeksi kolom dan pagination. Status kosong, putusnya akses, konflik penugasan, dan hasil yang belum dapat dikonfirmasi memiliki pesan tersendiri.

## Perubahan kontrak yang dipakai klien

- Mentor mengambil kandidat berdasarkan role anggota, status aktif dan grup kosong. Web dan Flutter memakai kondisi tersebut dalam satu UPDATE dan memeriksa baris yang terpengaruh. Klien kedua yang kalah dalam race meminta snapshot terbaru.
- Edge `admin-create-user` memeriksa JWT dan profil Super Admin aktif pada saat request. Aksi update membedakan `group_id: null` untuk melepas grup dari key yang dihilangkan untuk mempertahankan grup. Respons profil berisi `id, role, status_akun, group_id`. Klien web memuat ulang daftar setelah berhasil.
- Edge mencoba rollback provisioning saat pembaruan profil gagal. Jika kompensasi juga gagal, status 503 meminta operator memeriksa daftar akun. Untuk timeout, klien memuat ulang data tanpa mengulang pembuatan akun secara otomatis.
- Penggantian Murabbi menerapkan update bersyarat atas relasi grup yang diharapkan. Jika langkah kedua gagal, klien membaca ulang grup dan mencoba memulihkan penugasan lama ketika pointer masih kosong. Ini belum merupakan transaksi bersama. Penghapusan grup memerlukan nol sesi dan pelepasan referensi profil/Murabbi agar PostgreSQL dapat menghapus grup tanpa menghapus keanggotaan secara diam-diam.

## Status temuan

| ID | Bukti dan batas |
|---|---|
| A01 | Flutter memeriksa role/status terbaru sebelum operasi dan membatasi query mentor ke grup/kandidat yang sesuai. Kondisi update kandidat dan hasil konflik sudah diverifikasi pada fixture. Hak SELECT/UPDATE yang lebih luas pada RLS tabel profil belum berubah. |
| A04 | Edge di repository meminimalkan proyeksi respons dan menguji pemanggil salah role serta pemanggil nonaktif dengan token yang sama. Hak baca log amalan masih mengikuti policy existing. |
| A06 | Edge menerima pemutusan grup eksplisit. Jalur login NIM dan perubahan email tetap mengikuti kontrak Sprint 01. Konfirmasi email lintas perangkat masih memerlukan pengujian staging. |
| A11 | Fixture mencakup penggantian dan pelepasan Murabbi, penghapusan grup kosong, serta penolakan grup dengan riwayat sesi. Sinkronisasi pointer grup tetap bergantung pada trigger bersama. Penggantian bersamaan oleh dua operator dan kegagalan kombinasi langkah masih memerlukan kontrak transaksi dan uji staging. |

`ALLOW_OPERATIONS_WRITES` bernilai false secara default. Fixture lokal mengaktifkan aksi pada repository uji. Pengujian role server di staging membutuhkan akun sintetis dan penerapan Edge yang sesuai. Tidak ada perubahan migrasi, policy RLS, atau deployment Edge dalam Sprint 03.

## Menjalankan fixture lintas klien

Jalankan `node mobile/tool/operations_fixture.mjs` dari root untuk membuka fixture bersama pada loopback port 5191. Buka web Vite pada port 5192 menggunakan `VITE_SUPABASE_URL=http://127.0.0.1:5191` dan `VITE_SUPABASE_ANON_KEY=fixture-key`. Dari `mobile/` jalankan tiga tahap berikut pada instance fixture yang sama.

```sh
flutter test --dart-define=OPERATIONS_FIXTURE_PHASE=before_web test/operations_shared_test.dart
node tool/smoke_operations_web.mjs <lokasi-paket-playwright-core>
flutter test --dart-define=OPERATIONS_FIXTURE_PHASE=after_web test/operations_shared_test.dart
```

`node mobile/tool/verify_operations_edge.mjs` menjalankan handler Edge dengan layanan Auth dan database sintetis. Chromium untuk uji web dapat disiapkan melalui Playwright. Reset fixture dengan memulai ulang proses loopback sebelum mengulang ketiga tahap.

## Hasil pengujian

- Analyzer Flutter, 14 tes regresi, build web, dan APK Android debug flavor staging lulus. Tiga tes integrasi HTTP dijalankan terpisah pada fase fixture yang sesuai.
- Flutter dan Chromium berbagi satu instance fixture. Flutter menugaskan kandidat pertama, web melihat perubahan lalu menugaskan kandidat kedua, dan Flutter melihat keduanya setelah refresh. Dashboard web dan Flutter sama-sama menemukan sesi aktif fixture. Route Kelola Akun mengalihkan Murabbi.
- Fixture memverifikasi satu pemenang race assignment, akun nonaktif, Murabbi tanpa grup, penggantian Murabbi, pemulihan Murabbi sebelumnya saat update kedua disimulasikan gagal, pelepasan grup, dan penghapusan grup kosong. Riwayat sesi mencegah penghapusan.
- Handler Edge lokal lulus pemeriksaan JWT hilang, role salah, pemanggil nonaktif dengan JWT sebelumnya, respons minimum, pelepasan kelompok, dan jalur rollback provisioning. Aktivasi di Supabase staging dan pengujian perangkat tetap terbuka.
