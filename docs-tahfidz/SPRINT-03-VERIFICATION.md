# Sprint 03 Tahfidz | Secure peer pairing

**2 Desember 2026 WIB.** Baseline `main` di `d3d447c` dengan perubahan Sprint 01–02 di working tree. Migrasi aditif `20261202110000_tahfidz_pairing.sql` menambah sesi, daftar ayat, kredensial sementara, kunci internal, batas percobaan, log request, dan tujuh RPC. Parser QR dan kode manual tersedia pada web dan Flutter. Keduanya belum dihubungkan ke route atau tampilan scanner. [Kontrak pairing](DATABASE-CONTRACT.md#pairing-sprint-03)

## Invariant

- Penyetor berasal dari JWT anggota aktif. Penyimak harus anggota aktif dari kelompok yang sama atau Murabbi yang masih ditugaskan pada kelompok itu. Scope dan status diperiksa ulang saat klaim, konfirmasi, dan start. Kedua pihak mengonfirmasi secara terpisah sebelum sesi mulai. Semua waktu berasal dari server.
- QR memakai namespace `halaqah:tahfidz:v1:`, dengan payload yang dibentuk dari dua UUID acak. QR dan kode manual delapan karakter menunjuk token yang sama. Database menyimpan SHA-256 untuk QR dan hash berkunci untuk kode manual. Tabel kredensial, kunci, attempt, serta log ditutup bagi role klien melalui RLS dan grants.
- Sesi menunggu paling lama 30 menit. Masing-masing token berlaku maksimal lima menit. Klaim membuka jendela konfirmasi 15 menit. Rotasi mencabut pasangan kredensial sebelumnya. Kode manual dibatasi lima percobaan per akun dalam jendela satu menit.
- Lock profil diambil menurut UUID lalu dilanjutkan dengan lock sesi dan token. Klaim yang berhasil memasang satu penyimak dan mengonsumsi kedua cara masuk. Retry kuno tidak mengulang aksi. Respons penerbitan yang hilang dapat dipulihkan melalui `TOKEN_REISSUE_REQUIRED` dan rotasi dengan request ID baru.
- Sesi aktif yang masih berlaku memblokir archive/replace target. Jika salah satu peserta terhapus, sesi terbuka dibatalkan. Exam tetap ditolak sampai assignment dan rubrik tersedia.

## Verifikasi

| Pemeriksaan | Hasil |
|---|---|
| `node mobile/tool/replay_contract.mjs <pglite>` dan `node mobile/tool/replay_study.mjs <pglite>` | Lulus dengan 26 migrasi. Scope, akun stale, format QR, expiry, rotasi, retry, dua konfirmasi, pembatalan, dan persistensi rate limit lulus. Jumlah baris attendance tidak berubah. |
| `node mobile/tool/replay_tahfidz_pairing_concurrency.mjs <embedded-postgres>` | Lulus pada **PostgreSQL 17.12** lokal dengan dua koneksi klien dalam transaksi terpisah. Koneksi kedua teramati menunggu lock transaksi pertama. QR vs QR dan QR vs manual masing-masing berakhir dengan satu penyimak dan satu token terpakai. Tool uji dipasang di direktori sementara, di luar dependency aplikasi. |
| `npm run build`, `flutter analyze --no-pub`, `flutter test --no-pub` | Lulus. Flutter **57 lulus dan 4 dilewati** pada suite reguler. Web dan Flutter membaca fixture parser QR/kode manual yang sama. |
| Staging dry run | Menunjukkan dua migrasi pending dalam urutan target lalu pairing. Tidak ada seed operasional atau role tambahan. Sprint 02 dan 03 belum diterapkan ke staging ataupun produksi. |

## Graphify dan scanner

Graphify 0.9.32 diperbarui sebelum dan sesudah implementasi dengan scope source tersanitasi. Snapshot `graphify-out/2026-12-02-sprint-03-verified/` memuat **147 file, 1.978 node, 2.415 edge, 133 komunitas**, dibanding **141 file, 1.919 node, 2.335 edge, 135 komunitas** sebelumnya. Tidak ada file baseline yang hilang.

Kueri `parseTahfidzPairingQr useQrScanner MobileScanner tahfidz_claim_pairing_v1` dan pemeriksaan edge menunjukkan parser baru dipakai oleh fixture/replay, tanpa impor controller atau repository absensi. Adapter kamera existing dapat meneruskan hasil scan ke parser sesuai route. Pemilihan RPC tetap di fitur yang bersangkutan. Verifikasi ini mencakup batas parser dan backend; uji kamera di perangkat masih mengikuti sprint UI.
