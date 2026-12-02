# Sprint 01 Tahfidz | Fondasi, indeks Quran dan capability

**2 Desember 2026 WIB.** Baseline `main` di `d3d447c`. Migrasi `20261202090000_tahfidz_foundation.sql` menambah `tahfidz_config`, `tahfidz_pilot_groups`, `tahfidz_quran_ayah`, dan RPC `tahfidz_get_capabilities_v1()`. Web dan Flutter memiliki parser DTO versi 1 dan memakai satu fixture. Tidak ada perubahan pada route, dependency, payload existing, maupun migrasi terdahulu. [Kontrak foundation](DATABASE-CONTRACT.md#capability-sprint-01)

## Indeks Quran

Versi dataset `tanzil-metadata-1.0` diadaptasi dari metadata numerik Tanzil v1.0 (CC BY, © 2008–2009 Tanzil.info). SHA-256 XML sumber `8867c1d88191472adec9db694b3cd9f135b1a2ef580574d32cf888dcb22c5c7a`. Seed terdiri dari nomor surah, ayat, juz, ordinal, dan versi. Totalnya **114 surah, 6.236 ayat, dan 30 juz**. [Metadata Tanzil](https://tanzil.net/docs/quran_metadata)

Setiap respons `GET /api/v2/surat/{id}` dibandingkan dengan metadata untuk ID surah, `jumlahAyat`, dan urutan lengkap `nomorAyat`. Semua 114 respons cocok. Tanzil menentukan awal juz; eQuran memverifikasi bahwa kunci ayat dan penomorannya cocok. Fixture dan replay mencocokkan semua baris SQL, termasuk peralihan 2:141→2:142, 2:252→2:253, 18:74→18:75, serta awal juz 30 di 78:1. Hanya metadata numerik hasil validasi yang tersimpan. [Dokumentasi eQuran v2](https://equran.id/apidev/v2)

## Bukti pengujian

| Pemeriksaan | Hasil |
|---|---|
| `npm run build`, format Dart, `flutter analyze --no-pub`, `flutter test --no-pub` | Lulus. **55 tes lulus, 4 dilewati** pada suite standar. Dua tes baru menguji parser Flutter terhadap fixture yang sama dengan web. |
| `node mobile/tool/replay_study.mjs <pglite>` | Lulus dari DB kosong dengan 24 migrasi dan suite privasi amalan, catatan, serta bookmark. |
| `node mobile/tool/replay_contract.mjs <pglite>` | Lulus. Fixture profil/grup exist sebelum migrasi foundation. Pembacaan profil dan lookup NIM tetap identik sesudah upgrade. Suite lama memeriksa absensi, ASA, grup dan akses. Skenario baru memeriksa 14 hasil capability, validasi semua ayat, singleton, grants, dan cascade pilot melalui RPC penghapusan grup existing. |
| Staging `svuncbjrchcqjxelvgpp` | Dry run menunjukkan satu migrasi. Push memakai `--skip-vault`, tanpa seed operasional atau role tambahan. History lokal/remote mencatat migrasi foundation. Dry run berikutnya kosong. |
| Akses staging | Katalog mengonfirmasi 3/3 tabel foundation memakai RLS dan menolak akses tabel untuk role client. RPC hanya tersedia untuk `authenticated`, dengan `search_path` kosong. Data API anon menolak RPC dan akses tabel Quran dengan HTTP 401. Lookup NIM existing tetap memberi respons normal untuk ID sintetis yang tidak ada. |
| Capability staging | Ke-14 skenario diulang pada PostgreSQL staging dengan role SQL `authenticated` dan claim sintetis dalam satu transaksi rollback. Lulus untuk flag off, pilot/nonpilot, anggota tanpa grup, Murabbi tanpa penugasan, pending/nonaktif, profil hilang, dan Super Admin. Rollback fixture terverifikasi. |

Keadaan staging yang tersimpan adalah `enabled=false`, `pairing_enabled=false`, `exam_enabled=false`, `cross_group_enabled=false`, `pilot_only=true` dan **0 grup pilot**. Pengujian flag on hanya terjadi dalam transaksi fixture yang di-rollback. UI dan alur aplikasi existing tidak memanggil capability baru.

## Graphify dan dependency

Refresh sebelum/sesudah memakai Graphify **0.9.32**, scope source lokal tersanitasi, dan tanpa ekstraksi eksternal. Snapshot ada di `graphify-out/2026-12-02-sprint-01-verified/`.

| Metrik | Sebelum | Sesudah |
|---|---:|---:|
| File dengan node | 134 | 139 |
| Node | 1.866 | 1.895 |
| Edge | 2.251 | 2.288 |
| Komunitas | 132 | 135 |

Kueri `tahfidz_config tahfidz_pilot_groups tahfidz_get_capabilities_v1 parseTahfidzCapabilities` menunjukkan migrasi foundation, pembacaan grup/profil, dan hubungan parser web ke replay. Source memverifikasi bahwa RPC membaca config, pilot, profil, dan grup; FK baru mencakup penghapusan pilot secara cascade dan pelepasan referensi editor. Edge graf dari CTE `eligible` ke simbol absensi `_eligible` merupakan tabrakan nama pada ekstraksi, tanpa hubungan pada source. Fixture JSON tidak menghasilkan node, tetapi dikonsumsi oleh replay dan tes DTO. Lima file baru muncul di graf dan tidak ada file baseline yang hilang.

Sprint ini belum menambahkan target, pairing, penilaian, histori, atau tampilan Tahfidz. Sprint 02 dapat membaca indeks ayat secara internal setelah menegakkan akses melalui capability.
