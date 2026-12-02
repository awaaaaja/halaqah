# Sprint 02 Tahfidz | Target, milestone, dan latihan

**2 Desember 2026 WIB.** Baseline `main` di `d3d447c` dengan perubahan Sprint 01 yang sudah ada di working tree. Migrasi aditif `20261202100000_tahfidz_targets.sql` menambah tujuh tabel dan empat RPC. Route, UI, paket aplikasi, dan migrasi lama tetap sama. [Kontrak target dan latihan](DATABASE-CONTRACT.md#target-dan-latihan-sprint-02)

## Keputusan dan hasil

- Plan dibuat dari indeks kanonis Sprint 01. Contoh juz 2 dan 3 menghasilkan **237 ayat** dan tiga milestone, yaitu 2:142–252, 2:253–286, dan 3:1–92. Urutan input dan duplikasi juz diabaikan setelah validasi. Fixture juga mencakup pilihan juz yang tidak bersebelahan, awal juz 16 di tengah surah, dan perencanaan semua 6.236 ayat.
- Mutasi target diserialisasi melalui lock profil. Unique index parsial menjaga batas satu target aktif. Penggantian memerlukan `p_replace=true` dan mengarsipkan target lama dalam transaksi yang sama. Retry dengan masukan sama mengambil snapshot target yang dirujuk tanpa menggandakan baris. Retry lama sesudah penggantian tetap merujuk target arsip.
- Posisi latihan disimpan per target. State latihan ayat dapat digunakan kembali pada target yang beririsan. Proyeksi memisahkan jumlah ayat latihan, terverifikasi, dan perlu ulang. Replay membuktikan latihan saja menghasilkan nol ayat terverifikasi dan tidak mengubah bukti verifikasi sintetis yang sudah ada.
- Empat RPC hanya dieksekusi oleh `authenticated`. Tujuh tabel memakai RLS dan tidak memiliki grants baca/tulis langsung untuk role klien. Target dibatasi pada anggota aktif pemiliknya. Akun tanpa grup dapat membuat target hanya pada rollout global. Saat flag off, akses baca target milik sendiri tetap tersedia dan mutasi ditolak.

## Uji dan rilis

| Pemeriksaan | Hasil |
|---|---|
| `node mobile/tool/replay_contract.mjs <pglite>` | Lulus. Planner diuji langsung dengan fixture. Replay menguji 25 migrasi, scope antaranggota, pending/nonaktif/anon, grup pilot dan profil tanpa grup, unique index, replace/archive, retry dengan payload sama atau berbeda, serta cascade target dan posisi setelah akun sintetis dihapus. |
| `node mobile/tool/replay_study.mjs <pglite>` | Lulus dari DB kosong dengan 25 migrasi. Kebijakan amalan, catatan, dan bookmark tetap lulus. |
| `npm run build`, `flutter analyze --no-pub`, `flutter test --no-pub` | Lulus. Flutter **55 lulus, 4 dilewati** pada suite reguler. |
| `supabase db push --remote=svuncbjrchcqjxelvgpp --dry-run --skip-vault` | Hanya migrasi target yang terdaftar, tanpa seed atau role tambahan. Sprint 02 belum diterapkan ke staging atau produksi. |

PGlite membuktikan perilaku transaksi, idempotency berurutan, dan unique index. Perlombaan dua koneksi PostgreSQL nyata masih menjadi pemeriksaan staging sebelum rollout. Histori arsip dibaca berdasarkan ID. Daftar arsip, retensi log idempotency, dan penanganan sesi berjalan belum menjadi bagian kontrak sprint ini.

## Graphify

Refresh sebelum dan sesudah implementasi memakai Graphify **0.9.32** dengan salinan source tersanitasi. Snapshot Sprint 02 tersimpan di `graphify-out/2026-12-02-sprint-02-verified/`.

| Metrik | Sprint 01 | Sprint 02 |
|---|---:|---:|
| File dengan node | 139 | 141 |
| Node | 1.895 | 1.919 |
| Edge | 2.288 | 2.335 |
| Komunitas | 135 | 135 |

Kueri planner, pembuatan target, snapshot, dan penyimpanan latihan menunjukkan relasi ke indeks Quran, milestone, keanggotaan ayat, dan proyeksi. Pemeriksaan SQL menegaskan bahwa profil, config, dan pilot hanya dipakai untuk scope dan lock. Semua mutasi menulis ke tabel target Tahfidz. Fixture JSON dikonsumsi replay meski tidak membentuk node pada ekstraksi.
