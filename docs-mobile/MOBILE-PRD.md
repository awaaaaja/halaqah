# PRD Halaqah Mobile

**Status** — usulan Phase 00. Platform sasaran Android dan iOS dengan backend Supabase bersama web. Pilot di Android pada perangkat yang tersedia dan validasi iOS pada build macOS/perangkat fisik sebelum rilis masing-masing. Bahasa utama Indonesia, dengan dukungan teks Arab RTL pada pembaca Qur’an. Persona dan cakupan mengacu pada [audit](SYSTEM-AUDIT.md) dan [peta fitur](FEATURE-MAPPING.md).

## Tujuan produk

- Anggota dapat menampilkan QR dalam satu aksi dari beranda, mengisi amalan dengan status simpan yang jelas, dan melihat riwayat sendiri.
- Murabbi dapat membuka sesi dan memproses banyak peserta berurutan dengan kamera native, termasuk koreksi, tanpa kehilangan konteks kelompok atau sesi.
- Super Admin dapat menangani akun dan kelompok yang memerlukan tindakan, melihat status operasional, serta menghasilkan laporan dengan filter yang sama seperti tampilan.
- Dua klien menangani pengguna, QR, sesi, catatan dan nilai yang sama. Perubahan yang sah dari salah satu klien terlihat dari klien lain ketika datanya dimuat ulang atau peristiwa Realtime diterima.

## Lingkup dan urutan peluncuran

| Lingkup | Isi |
|---|---|
| **Pilot inti** | Email/NIM login dan secure session, status akun, daftar sesuai konfigurasi, profil dan role shell. QR, buka/tutup sesi, scan massal bertahap, koreksi, daftar anggota dan riwayat. Dashboard operasional dasar serta akun/kelompok/approval Super Admin. |
| **Paritas rilis** | Amalan dan monitoring, catatan privat, Qur’an/tafsir/audio/bookmark, penilaian ASA dan periode, XLSX/PDF absensi, PDF amalan dan penilaian, share PNG. Realtime lingkup sempit, cache publik dan dukungan jaringan lemah. |
| **Setelah paritas** | Push dengan opt-in dan preferensi, local unlock biometrik, draft terenkripsi lintas restart bila dibutuhkan, sinkronisasi offline lanjutan, laporan angkatan, evaluasi Pretest/Posttest bila ada kebutuhan produk. Distribusi web tetap berjalan penuh sepanjang migrasi. |

## Persyaratan dan acceptance criteria

| ID | Cerita dan kriteria teruji |
|---|---|
| M01 · Auth | Sebagai pengguna, saya dapat masuk dengan email atau NIM. Setelah restart sesi yang valid dipulihkan ke role yang benar. Pending mendapat “Periksa status” dan logout. Akun nonaktif, JWT kedaluwarsa tanpa refresh, atau role hilang tidak membuka shell. Error jaringan saat cek profil memiliki tombol coba lagi. |
| M02 · Onboarding | Admin berwenang dapat membuat akun melalui jalur server, melihat hasil, dan mengubah status. Jika signup mandiri diaktifkan, peserta baru menuju pending atau instruksi konfirmasi email yang sesuai. Duplikasi NIM, email, dan konflik grup muncul sebagai error yang dapat ditindaklanjuti. Setelah perubahan status/role/grup, mobile me-refresh data dan menutup halaman yang sudah di luar scope. |
| M03 · QR dan riwayat | Anggota aktif membuka QR dari beranda dalam satu tap. Kartu hasil web dan Flutter terbaca dari scanner keduanya pada perangkat uji. Riwayat memberi status, tanggal, jam lokal, konteks sesi dan empty state. Setelah pindah grup, hasil mengikuti kontrak riwayat yang sudah divalidasi. Share hanya via aksi jelas. |
| M04 · Sesi | Murabbi yang punya grup melihat sesi aktif atau CTA “Buka sesi”. Dua pembukaan serentak menyisakan satu sesi. Tutup mengakhiri input absen, menampilkan ringkasan dan mengembalikan kamera ke keadaan idle. Murabbi tanpa grup mendapat petunjuk menghubungi Super Admin. |
| M05 · Scan | Pindai QR → tampil profil ringkas/status → konfirmasi satu kali → status tersimpan → kembali siap. Target luar grup/nonaktif atau QR asing memperoleh pesan aman. Duplikat menunjukkan entri yang ada. Kamera tanpa izin, background, dan pergantian kamera tidak menghilangkan sesi. Koreksi/hapus mengikuti scope dan konfirmasi. Saat jaringan putus, transaksi yang belum jelas diperiksa ulang sebelum retry. |
| M06 · Kelompok | Murabbi melihat anggota aktif di grupnya dan dapat menugaskan calon aktif yang belum punya grup. Super Admin dapat menambah/edit grup, mengatur mentor/anggota, memproses approval, serta mendapat penjelasan bila grup masih memiliki sesi. Uji konflik assignment dan konsistensi pointer. |
| M07 · Amalan | Anggota mengisi aktivitas pada tanggal yang dipilih, melihat skor 0–35 dan status simpan. Hari berhalangan menunjukkan 24,5 (70%). Kalender/progres punya state “belum tercatat”, “berhalangan”, dan “tercatat”. Pengiriman yang tertunda tetap pada tanggal asal dan retry mempertahankan input. |
| M08 · Monitoring amalan | Mentor bisa memilih bulan, membuka anggota dalam grup, melihat metrik dan ekspor. Super Admin bisa memfilter grup dan mengekspor ringkasan atau detail. Penyaringan konsistensi menghasilkan hitungan sesuai [logika bisnis](BUSINESS-LOGIC.md#4-amalan-yaumi). Izin backend divalidasi sebelum memakai data peserta. |
| M09 · Catatan | Anggota dapat mencari, membuat, membuka, mengubah, dan menghapus catatan sendiri. Materi/isi wajib, tag rakit ulang, dan halaman gagal simpan menjaga draft sementara. Pengguna lain, termasuk admin, tidak menerima isi atau metadata catatan. |
| M10 · Qur’an | Anggota melihat daftar surat dan pencarian, membaca Arab dan terjemahan, membuka tafsir, memutar audio pilihan dan melanjutkan dari bookmark Supabase. Konten publik yang pernah tersimpan dapat dibaca offline. Bookmark dan audio menunjukkan status ketika operasi perlu koneksi. |
| M11 · Periode dan nilai ASA | Super Admin mengelola periode multi-tanggal. Mentor membuka peserta aktif di grupnya dan menyimpan rubrik integer 0–100 dengan hasil DB. Batch memerlukan konfirmasi dampak dan memperlihatkan hasil per peserta. Skor impor bertahan kecuali pengguna berwenang memilih mengubahnya. Jika periode aktif kosong/ganda, tampilkan langkah pemulihan. |
| M12 · Hasil dan kerahasiaan ASA | Anggota melihat nilai kehadiran dan amalan miliknya per periode. Ranking, skor manual, total/grade internal dan catatan mentor hanya sampai role yang berhak. Verifikasi via request backend dan model Dart yang berbeda. Peringkat dan PDF menampilkan label “belum dinilai” sesuai keadaan row. |
| M13 · Laporan | Super Admin melihat statistik dan detail sesi. Filter tanggal/grup/status menghasilkan preview, XLSX dan PDF yang konsisten, dengan dukungan file banyak halaman. Ekspor PDF amalan dan ASA mengikuti role/ruang lingkup. Batasi ukuran dataset dan beri hasil yang eksplisit jika pekerjaan dibatalkan atau gagal. |
| M14 · Pengalaman umum | Layar 320 dp, tablet, teks 200%, TalkBack/VoiceOver dan reduced motion lolos alur inti. State jaringan, kosong, error dan akses ditolak dapat dibedakan. Aplikasi memulihkan navigasi setelah rotasi/resume tanpa sukses palsu atau akses lintas akun. |

## Perilaku native dan privasi

| Kemampuan | Keputusan produk |
|---|---|
| Kamera | Izin diminta ketika pengguna mulai scan. Back camera default, torch dan switch hanya pada perangkat yang mendukung. Kamera berhenti saat overlay konfirmasi, background, logout, atau pindah tab. |
| Haptik | Umpan balik ringan untuk scan yang tersimpan dan peringatan duplicate. Dapat dikurangi dan disertai label visual/aksesibel. |
| Secure session | Simpan data sesi minimum SDK di Keychain/Keystore melalui adapter secure storage. Password tidak dipersist. Logout mengganti scope dan membersihkan data privat di memori, channel dan file sementara. |
| Biometrik | P2, opt-in sebagai unlock lokal pada sesi yang masih sah. Jaga fallback login dan invalidasi saat role/status berubah atau enrollment biometrik berubah. |
| Offline | Rilis pertama dapat membaca cache publik Qur’an dan mempertahankan draft layar yang belum terkirim. QR yang sudah terbuka dapat tetap dirender selama konteks user aktif masih valid di memori. Ambil ulang setelah cold start. Attendance, ASA, assignment, akun dan ekspor data server memerlukan koneksi. |
| Push | P2 untuk pengingat amalan, status akun, atau perubahan kegiatan jika ada sumber event yang stabil. Gunakan token perangkat per user dengan pencabutan saat logout, opt-in, pengaturan kategori dan tautan yang dicek ulang oleh guard. Payload hanya memberi informasi umum. |
| Distribusi | Mulai lewat kanal uji internal. Tentukan jalur distribusi sesuai pengguna institusi. Bila rilis toko mendukung pembuatan akun, desain alur permintaan penghapusan akun dan retensi attendance sebelum publikasi, termasuk titik masuk yang diwajibkan masing-masing toko. `nonaktif` adalah perubahan status operasional. [Apple](https://developer.apple.com/go/?id=ar-ad-support) · [Google Play](https://support.google.com/googleplay/android-developer/answer/13327111?hl=en) |

Data sensitif meliputi identitas peserta, detail ibadah dan alasan, catatan, nilai internal serta token. Untuk ekspor tampilkan cakupan yang akan dibagikan. Data observabilitas cukup berupa tipe aksi, kategori hasil, versi, durasi, dan identitas korelasi acak. Catatan dan nilai tidak muncul di notifikasi, analytics, maupun contoh QA.

## Target pengukuran awal

Target usulan berikut dilacak pada perangkat fisik Android kelas menengah dan satu iPhone yang didukung, profil mode, akun sintetis, setelah koneksi stabil. Catat model, OS, versi build, ukuran dataset, jaringan, dan jumlah sampel. Sesuaikan minimum OS setelah baseline paket.

| Ukuran | Target awal sebelum rilis |
|---|---|
| Peluncuran | p95 ≤ 3 detik hingga shell/layar login interaktif selama 20 peluncuran dingin, termasuk kondisi loading yang dapat dipahami. |
| Scan | p95 ≤ 2 detik dari QR terdeteksi ke panel konfirmasi pada koneksi stabil. p95 ≤ 2 detik dari submit ke hasil tersimpan, ukur terpisah. Lulus scan 30 kartu sintetis beruntun, tanpa duplikasi dan leak kamera. |
| Frame | Sekurangnya 95% frame dalam 16,7 ms pada layar 60 Hz untuk scroll daftar, pindah tab dan kalender. Ukur saat Realtime dan ekspor berbagi proses. |
| Laporan | 1.000 baris fixture → file dapat dibuka dengan row/header benar. Target ≤ 5 detik untuk pembuatan file lokal setelah snapshot siap. Tampilkan progress untuk proses yang lebih lama. |
| Kualitas | Semua jalur kritis M01–M14 dan uji izin kontrak lulus di staging. Beta berjalan tanpa crash yang terdeteksi pada alur inti perangkat uji. Ukur ukuran unduh per platform, dengan anggaran awal ≤ 35 MB per varian distribusi. |
