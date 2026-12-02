# Sprint 05 Tahfidz | Ujian dan versi rubrik

**2 Desember 2026 WIB.** Baseline `main` di `d3d447c` dengan perubahan Sprint 01–04 di working tree. Migrasi aditif `20261202130000_tahfidz_exam_rubrics.sql` menambah penugasan penguji, rubrik, dan audit perubahan oleh staf. RPC pairing/review v1 mempertahankan signature. [Kontrak ujian dan rubrik](DATABASE-CONTRACT.md#ujian-dan-rubrik-sprint-05)

## Keputusan implementasi

- Rubrik v1 berbobot **1:1:1**, ambang **75**, dan cakupan minimum **100% ayat pilihan berhasil**. Flag ujian dan delegasi Murabbi dimulai nonaktif. Super Admin menerbitkan versi baru dengan mengganti pointer aktif. Sesi dan asesmen memakai ID versi yang dipilih ketika sesi dibuat, dan isi versi lama tidak dapat diubah atau dihapus melalui alur normal.
- Penugasan berlaku untuk penguji aktif di grup yang sesuai. Super Admin dapat mengatur penugasan lintas grup. Murabbi memerlukan delegasi, hanya bisa mengatur grup yang sedang ditanganinya, dan tidak dapat menunjuk diri sendiri. Pencabutan berlaku pada klaim, start, dan pengajuan review berikutnya. Hasil yang sudah sah dikirim tetap dapat diterima penyetor selama scope sesi masih berlaku.
- Server menerima tiga skor integer 0–100, menghitung nilai akhir berbobot, cakupan berdasarkan proporsi ayat pilihan yang lulus, dan keputusan kelulusan. Cakupan dinilai sebelum pembulatan tampilan. Penyimakan menyimpan field skor null. Ikhtibar hanya menerima mode ujian, dan rentang sampel mengikuti milestone kanonis.

## Pengujian dan hasil

| Pemeriksaan | Hasil |
|---|---|
| `node mobile/tool/replay_contract.mjs <pglite>` dan `node mobile/tool/replay_study.mjs <pglite>` | Lulus dengan 28 migrasi. Uji mencakup delegasi, grup lain, akun tanpa assignment, revoke sebelum klaim/start/submit, pindah grup, flag off, mode mismatch, skor null atau invalid, dan retry RPC staf serta review. |
| `node mobile/tool/replay_tahfidz_pairing_concurrency.mjs <embedded-postgres>` | Lulus di PostgreSQL 17.12 lokal, termasuk suite ujian dan regresi konkurensi pairing serta finalisasi penyimakan. |
| Rubrik dan penilaian | V1 memberi nilai **85** dan cakupan **50%** pada ujian sampel, sehingga gagal. Perubahan rubrik saat ujian berjalan tidak mengubah v1 pada sesi itu. Sesi baru memakai v2 dan menghasilkan **95** dengan cakupan **50%** sesuai kebijakan baru. Uji batas 0, 74,67, 75, 100, serta tampilan 66,67% di bawah ambang tepat juga lulus. |
| Akses dan kompatibilitas | Tiga tabel baru memakai RLS dan tanpa grants tabel untuk client. Bidang skor penyimakan tetap null. Fingerprint data ASA sebelum dan sesudah pengujian identik. |
| Build dan Flutter | `npm run build`, `flutter analyze --no-pub`, dan `flutter test --no-pub` lulus. **57 tes Flutter lulus, 4 dilewati** pada suite standar. |
| Dry run staging | Sprint 02–05 masih pending sesuai urutan. Tidak ada seed operasional atau role tambahan. |

## Graphify

Graphify 0.9.32 diperbarui sebelum dan sesudah Sprint 05 dengan scope source tersanitasi. Snapshot `graphify-out/2026-12-02-sprint-05-verified/` memuat **151 file, 2.049 node, 2.539 edge, dan 143 komunitas**. Baseline Sprint 04 memuat 149 file, 2.011 node, 2.470 edge dan 137 komunitas. Tidak ada file baseline yang hilang.

Kueri `tahfidz_score_exam tahfidz_exam_authorized tahfidz_set_examiner_v1 tahfidz_rubrics` menelusuri simpul ujian ke migrasi Tahfidz baru. Pemeriksaan edge dan SQL menunjukkan perhitungan ujian membaca rubrik Tahfidz dan hasil ayat. Migrasi ujian tidak merujuk tabel ASA, amalan, atau fungsi grading ASA.
