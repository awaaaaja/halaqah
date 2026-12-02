# Sprint 04 Tahfidz | Review penyimakan dan finalisasi

**2 Desember 2026 WIB.** Baseline `main` di `d3d447c` dengan perubahan Sprint 01–03 di working tree. Migrasi aditif `20261202120000_tahfidz_listening_review.sql` menambah asesmen, hasil per ayat dan keputusan per revisi. Submit, resolve, dan pembacaan snapshot sesi tersedia melalui RPC. [Kontrak review penyimakan](DATABASE-CONTRACT.md#review-penyimakan-sprint-04)

## Perilaku yang terverifikasi

- Satu sesi memiliki dua perspektif. Hanya penyimak terkait dapat mengirim review dan hanya penyetor terkait dapat menyetujui atau meminta koreksi. Akun lain, penyimak nonaktif, spoofed actor/count, dan revisi stale ditolak.
- Review menerima tepat satu hasil untuk tiap ayat pilihan. Uji mencakup duplikat, ayat hilang, ayat dari luar rentang, JSON salah bentuk, status invalid, komentar terlalu panjang dan skor ujian pada penyimakan. Jumlah ayat dan durasi dihitung oleh server.
- Pengajuan yang disengketakan tetap tersimpan saat resubmit membuat revisi baru. Retry dengan request ID yang sama, termasuk urutan ayat yang berbeda, membaca snapshot tanpa menambah revisi. Retry dengan payload berbeda ditolak.
- Progres nol sebelum persetujuan. Accept mengikat asesmen final, keputusan, waktu selesai dan proyeksi dalam satu transaksi. Proyeksi mempertahankan latihan, mengabaikan ayat `not_tested`, dan mengambil hasil diuji terbaru ketika sesi yang tumpang tindih disetujui dalam urutan berbeda. Data absensi, amalan, dan ASA tetap identik pada snapshot sebelum/sesudah fixture.

## Bukti transaksi dan baseline

| Verifikasi | Hasil |
|---|---|
| Replay PGlite `replay_contract.mjs` dan `replay_study.mjs` | Lulus dengan 27 migrasi. Fixture menguji dua perspektif, otorisasi, keputusan append-only, penghapusan peserta pada sesi nonfinal, dan progres per ayat. |
| Injeksi gagal pada proyeksi | Lulus di PGlite dan PostgreSQL 17.12 lokal. Constraint sintetis menolak write progres. Sesi tetap `reviewed`, tanpa keputusan, pointer final, atau receipt accept. Retry setelah constraint dilepas menyelesaikan sesi satu kali. |
| PostgreSQL 17.12 dua koneksi | Lulus. Selama accept belum commit, koneksi lain masih melihat `reviewed` dengan nol baris progres. Dispute bersamaan menunggu lock lalu ditolak `STALE_REVISION`. Sesudah commit, satu keputusan final dan dua baris progres terlihat bersama. Harness berada di `mobile/tool/replay_tahfidz_pairing_concurrency.mjs`. |
| Build dan Flutter | `npm run build`, `flutter analyze --no-pub`, dan `flutter test --no-pub` lulus. **57 tes Flutter lulus, 4 dilewati** pada suite standar. |
| Staging dry run | Tiga migrasi pending berurutan, yaitu target, pairing, dan review. Tidak ada seed atau role tambahan. Penerapan staging dan produksi tetap tertunda. |

## Graphify

Graphify 0.9.32 diperbarui sebelum dan sesudah perubahan memakai salinan source tersanitasi. Snapshot Sprint 04 di `graphify-out/2026-12-02-sprint-04-verified/` memuat **149 file, 2.011 node, 2.470 edge, dan 137 komunitas**. Baseline Sprint 03 memuat 147 file, 1.978 node, 2.415 edge dan 133 komunitas. Tidak ada file baseline yang hilang.

Kueri submit, resolve, hasil per ayat, dan proyeksi ditelusuri ke SQL. Write finalisasi terbatas pada tabel Tahfidz. Snapshot target Sprint 02 membaca proyeksi yang sama. Sprint ini belum menambah UI, rubrik ujian, atau void administratif.
