# SYSTEM AUDIT | Halaqah Tahfidz

**Baseline audit statis:** 2 Desember 2026, `awaaaaja/halaqah`, `main`, tree HEAD `e6cf1c728e5fbb866642a683a6ccd4c9515664d9` (549 entri, 23 migrasi SQL). [Snapshot repository](https://github.com/awaaaaja/halaqah/tree/e6cf1c728e5fbb866642a683a6ccd4c9515664d9).

Dokumen ini adalah titik awal pekerjaan brownfield, bukan sertifikasi bahwa aplikasi production bebas bug. Audit membaca tree dan sejumlah file sumber melalui GitHub. Tidak ada build, test runtime, perubahan repo, akses database cloud, maupun pembaruan Graphify lokal yang telah dilakukan dalam penyusunan dokumen ini. Sprint 00 memvalidasi ulang semua asumsi terhadap checkout yang benar.

## 1. Graphify: wajib sebelum dan sesudah perubahan

`.gitignore` memasukkan `graphify-out`; output lokal tidak ada di tree GitHub. `docs-mobile/SYSTEM-AUDIT.md` mencatat graph lama berasal dari `3066ed16` dan arsip `ff34b0b2`, berbeda dengan baseline mobile `4823d8b` pada 48 file. Angka itu historis, bukan hasil penghitungan ulang sekarang. Jangan menggunakan graph tersebut sebagai gambaran HEAD terkini tanpa refresh.

Jalankan dari root checkout yang dipakai coding agent (contoh PowerShell, sesuaikan direktori aktual):

```powershell
 git status --short
 git rev-parse HEAD
 git branch --show-current
 graphify --help
 Get-ChildItem graphify-out -Force -ErrorAction SilentlyContinue
 if (Test-Path graphify-out/GRAPH_REPORT.md) { Get-Content graphify-out/GRAPH_REPORT.md }
```

Baca `graph.json` secara terarah melalui Graphify, bukan mencetak seluruh graph. Sebelum scanning, pastikan scope/ignore Graphify versi lokal mengecualikan data peserta, credentials, `.env*`, backup, data provisioning, seed berisi identitas, spreadsheet, dokumen akun, file build, `node_modules`, `.dart_tool`, cache, Git internals dan output graph. Jangan menggunakan `--no-gitignore`. `.gitignore` saja tidak cukup karena sebagian file berisiko ada di tracked tree. Jika tool tidak dapat memastikan pengecualian, gunakan workspace source-only tersanitasi (struktur relatif dipertahankan), tanpa data peserta; dokumentasikan keterbatasan tersebut. Jangan mengirim source/data ke provider eksternal tanpa otorisasi.

Baseline Sprint 00 memakai workspace sementara dengan allowlist source. Pakai snapshot `graphify-out/2026-12-02-sprint-00-verified/` dengan opsi `--graph` untuk kueri baseline. Untuk sprint berikutnya, ulangi ekstraksi sebelum dan sesudah perubahan pada workspace allowlist yang sama. Sertakan source baru dari sprint aktif dan audit manifest sebelum memakai hasil graf. [Scope dan hasil verifikasi ulang](SPRINT-00-AUDIT.md#9-verifikasi-ulang-checkout-dan-acceptance-sprint-00)

Setelah memastikan scope, gunakan perintah yang didukung instalasi:

```powershell
# Incremental bila graph kompatibel dan tersedia
 graphify update .
# Bila command berbeda, gunakan help atau skill /graphify . --update.
# Jika graph belum ada/tidak kompatibel, jalankan build penuh melalui skill /graphify .
 graphify query "How do authentication, profile roles and group scope connect to Vue routes, Flutter providers and Supabase RLS?"
 graphify query "How do attendance QR tokens and scanner callbacks reach session validation and attendance writes?"
 graphify query "Where do Quran reader, bookmarks, audio, caching and surah metadata connect across web and mobile?"
 graphify query "Which functions and tables depend on profiles, groups, delete_group_safely and account lifecycle?"
 graphify query "How do ASA assessment, Amalan Yaumi, export reports and attendance depend on shared database contracts?"
```

Referensi sintaks: [Graphify upstream](https://github.com/Graphify-Labs/graphify), [CLI](https://www.graphiffy.com/docs/cli). Jangan memasang versi baru atau mengubah konfigurasi global tanpa kebutuhan. Catat versi, HEAD, dirty state, scope, waktu update, hasil query, dan hubungan yang belum bisa dibuktikan. Periksa hasil terhadap source dan migrasi. Pada setiap sprint yang mengubah kode, SQL, dependency, routing atau dokumen kontrak: baca graph sebelum edit, update graph setelah edit/test, jalankan query terkait, dan catat perubahan node/edge atau hubungan yang tidak terdeteksi. Jika graph gagal, catat error dan lakukan trace source; jangan mengaku graph sudah update. Refresh juga setelah rebase/pull dan sebelum rilis. Output Graphify tetap lokal, bukan artefak Git.

## 2. Arsitektur yang teridentifikasi

| Lapisan | Source / temuan | Implikasi |
|---|---|---|
| Web | `package.json`: Vue 3.5, Vite, Pinia, Vue Router, Tailwind 3, Supabase JS, Chart.js, v-calendar | Ikuti pola composable, store, lazy view; jangan migrasi framework. |
| QR web | `qrcode`, `html5-qrcode`; `src/composables/useQrScanner.js` adalah scanner callback generik dengan cooldown 3 detik | Reuse kamera, pisahkan parser dan RPC Tahfidz. |
| Web auth | `src/router/index.js` menggunakan `authStore`, redirect login/pending/nonaktif, role `user`, `admin`, `super_admin` | Tambah route saja; jangan ubah redirect map atau role. |
| Quran web | `useQuran.js` dan `quranStore.js`: eQuran.id v2, `BacaSuratView.vue` audio dan bookmark | Gunakan provider konten yang ada; buat konteks latihan terpisah. |
| Mobile | `mobile/pubspec.yaml`: Flutter, Riverpod, GoRouter, Supabase Flutter, mobile_scanner, qr_flutter, just_audio | Feature-based, manual provider override dan fixture test. |
| Mobile auth | `mobile/lib/core/auth/session.dart`: Role.member/mentor/operator, status aktif/pending/nonaktif, refresh dan sign-out | Tidak menambah enum role; gunakan scope sesi terverifikasi. |
| Mobile route | `mobile/lib/app/app.dart`: `_activeDestination`, `_studyRoutes`, `_StudyNavigator`, shell per role | Tambah feature route dengan allowlist yang sesuai; test deep link dan back. |
| Mobile DI | `mobile/lib/main.dart`: `ProviderScope` dengan repository override | Registrasi Tahfidz repository baru, jangan ubah existing provider behavior. |
| Mobile Quran | `mobile/lib/features/study/quran_page.dart`: `QuranContent` injectable, cache eQuran.id, `_SurahPage` privat, bookmark dan audio | Reuse `QuranContent`, jangan bergantung pada widget privat; pertahankan offline cache. |
| Database | `supabase/migrations/` (23 SQL), `profiles`, `groups`, `sessions`, `attendances`, `daily_worship_logs`, `notes`, `quran_bookmarks`, `penilaian_asa`, `asa_settings` | Additive migration dan namespace `tahfidz_`. |
| Release | `docs-mobile/STAGING-HANDOFF.md`, `RELEASE-RUNBOOK.md`, dev/staging/prod flavors | Uji pada staging terpisah, client lama tetap berfungsi. |

```mermaid
flowchart LR
  W[Vue web] --> A[Existing Auth and profile scope]
  M[Flutter mobile] --> A
  A --> E[Existing attendance / study / ASA / operations]
  A --> T[New Tahfidz feature]
  E --> DB[(Supabase existing tables)]
  T --> RPC[Tahfidz RPC and RLS]
  RPC --> TD[(Tahfidz tables)]
  RPC -->|read only identity and scope| DB
  Q[eQuran.id reader] --> E
  Q --> T
```

## 3. Dependency dan risiko yang perlu diperiksa

| Dependency | Invariant | Risiko / respons |
|---|---|---|
| `profiles.id = auth.users.id`; `status_akun` | JWT tidak cukup, actor aktif | Semua RPC Tahfidz cek actor aktif dan scope. |
| `profiles.group_id`, `groups.murabbi_id` | Admin hanya kelompok yang sah; satu murabbi sesuai kontrak existing | Pairing dan monitoring dibatasi; uji pindah anggota dan ganti murabbi. |
| `profiles.qr_token`, sesi/attendance | Token persisten untuk absensi | QR Tahfidz sementara, namespace berbeda. Tidak memanggil mutasi absensi. |
| `delete_group_safely`, penghapusan akun | Operasi existing tidak boleh gagal akibat FK baru | Uji lifecycle; gunakan snapshot group UUID tanpa FK restriktif, relasi histori user dengan kebijakan eksplisit. |
| `penilaian_user_view`, ASA RPC overload | Web dan mobile menggunakan kontrak terjaga | Jangan gabungkan skor Tahfidz. |
| `daily_worship_logs.bacaan_quran` | Amalan mandiri, bukan verifikasi hafalan | Jangan write otomatis. |
| `quran_bookmarks` | Bookmark baca mandiri | Posisi latihan Tahfidz tersendiri. |
| PWA service worker | Aset web lama dapat masih di-cache | Test update dan kompatibilitas versi, jangan cache response privat Tahfidz. |
| SQL grants/RLS | Policy profil hardening membatasi direktori | Jangan membuka akses profil global untuk mencari teman. RPC pasangan minimal. |
| Realtime | Event bisa duplicate/terlambat | Refetch authoritative snapshot, jangan gunakan event sebagai otorisasi. |

## 4. Migrasi terbaru dan baseline staging

`20261201090000_harden_asa_and_worship.sql`, `20261201091000_harden_profile_and_attendance.sql`, `20261201092000_atomic_group_operations.sql`, `20261201093000_sync_confirmed_email.sql`, `20261201100000_fix_sync_murabbi_search_path.sql` adalah lima migrasi terakhir yang terlihat. File hardening profil memakai helper scope dan `SECURITY DEFINER SET search_path = ''`; operasi grup memakai RPC dan lock. Jangan rewrite migration ini. Dokumentasi staging 1 Desember menyebut 23/23 migrasi dan 83/83 pemeriksaan Data API lulus; itu hasil tercatat, belum diuji ulang oleh audit ini. Uji perangkat dan distribusi masih disebut terbuka.

## 5. Sprint 00: bukti yang harus dihasilkan

- Periksa checkout lokal termasuk perubahan belum commit; rekam diff antara baseline audit dan HEAD aktual, jangan reset perubahan orang lain.
- Baca root `AGENTS.md`, `docs-mobile/AGENTS.md`, `docs-mobile/SUPABASE-CONTRACT.md`, `STAGING-HANDOFF.md`, `RELEASE-RUNBOOK.md` dan source yang graph tunjukkan. Verifikasi SQL secara berurutan dan katalog staging read-only bila tersedia.
- Identifikasi fungsi role, policy grants, cara hapus akun dan grup, navigasi semua role, batas API Quran, QR lifecycle, cache service worker dan dependency test.
- Jalankan baseline tests dari [REGRESSION-TEST](REGRESSION-TEST.md) hanya lokal/staging; bedakan gagal sebelumnya dengan regresi baru.
- Buat catatan temuan aktual: file/simbol, hubungan graph, bukti source, risiko, dampak, keputusan dan tes. Update dokumen terkait jika baseline berbeda. Hasil validasi checkout, sanitasi Graphify, dependency map, baseline test, dan risiko integrasi Tahfidz ada di [Sprint 00 audit](SPRINT-00-AUDIT.md).

## 6. Privasi repository

Repo berstatus public pada waktu audit. Nama file akun, peserta, mentor, provisioning dan backup terlihat, namun isi tidak dibuka. Jangan gunakan sebagai fixture atau masukkan ke Graphify. Pemilik perlu meninjau eksposur dan melakukan rotasi rahasia serta remediasi history bila memang ditemukan kebocoran. Jangan mengubah histori atau akses repo tanpa persetujuan.

Baca juga [PRD](PRD.md), [Integration Map](INTEGRATION-MAP.md), [Database Contract](DATABASE-CONTRACT.md), dan [Sprint Prompt](SPRINT-PROMPT.md).
