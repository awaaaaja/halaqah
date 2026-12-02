# SPRINT 00 AUDIT | Baseline, Graphify, Dependency & Regression Risk

**Tanggal:** 2 Desember 2026
**Branch:** `main`
**HEAD saat audit:** `d3d447ce9561aef3c52fc4ba6af8fd44cca57514`
**Baseline dokumen:** `docs-tahfidz/SYSTEM-AUDIT.md` mencatat `e6cf1c728e5fbb866642a683a6ccd4c9515664d9`
**Graphify:** `graphifyy[sql]` 0.9.32 (Python 3.12, dipasang via `uv tool`)
**Scope sprint:** audit dan bukti baseline. **Tidak ada perubahan source code, migrasi, kontrak, atau data.**

Bagian 1–8 merekam audit awal. [Verifikasi ulang checkout](#9-verifikasi-ulang-checkout-dan-acceptance-sprint-00) memuat snapshot Graphify dengan scope yang lebih ketat, hasil baseline tambahan, dan koreksi interpretasi.

---

## 1. Ringkasan

Sprint 00 selesai dengan tiga hasil utama:

1. **Graphify dibersihkan dan dibangun ulang.** Rebuild sebelumnya memuat 59 node dari dokumen berisi identitas peserta (`ACCOUNTS.md`, `LAPORAN_DATA_ANGGOTA.md`) dan membaca berkas backup/provisioning/seed. Sanitasi `.graphifyignore` + rebuild lokal berbasis AST menghasilkan graph 2.380 node / 2.792 edge / 194 komunitas dengan cakupan **133/133 file kode** pada `src/`, `mobile/lib`, `mobile/test`, `mobile/tool`, `supabase/`, dan `scripts/`.
2. **Dependency map diverifikasi terhadap source.** Titik integrasi Tahfidz teridentifikasi di router web, `BottomNav`, scanner web, reader Quran web/mobile, `app.dart` Flutter, DI `main.dart`, serta kontrak Supabase (`profiles`, `groups`, `delete_group_safely`, `auth.admin.deleteUser`, publikasi Realtime).
3. **Baseline testing dijalankan.** Web build, format, analyze, 53 tes Flutter, replay 23 migrasi pada PGlite, replay amalan, replay ASA, dan verifikasi Edge Function lulus. Empat skrip dilewati karena memerlukan browser/temp dependency/staging dan tidak relevan untuk mutasi Sprint 00.

Temuan berisiko tertinggi bukan pada Tahfidz, melainkan pada **jalur hapus akun existing** dan **FK ke `groups`/`profiles`** yang harus dihormati desain Tahfidz. Keduanya dirinci di §6.

---

## 2. Graphify

### 2.1 Tool dan perintah

| Item | Nilai |
|---|---|
| Versi | `graphify 0.9.32` (`graphifyy[sql]==0.9.32`) |
| Runtime | Python 3.12.16 via `uv tool` |
| Parser | AST lokal + `tree-sitter-sql` 0.3.13 |
| Build | `graphify extract . --code-only --max-workers 4` |
| Report | `graphify cluster-only .` |
| Hook | `post-commit`, `post-checkout`, merge driver aktif (dipasang sebelumnya) |

Tidak ada API key LLM pada environment, sehingga ekstraksi semantik dokumen tidak dijalankan dan source tidak dikirim ke provider eksternal.

### 2.2 Temuan sanitasi (temuan F1)

Rebuild 2 Desember sebelum sanitasi masih memuat:

| Berkas | Node di graph | Isi |
|---|---:|---|
| `ACCOUNTS.md` | 52 | daftar akun peserta |
| `LAPORAN_DATA_ANGGOTA.md` | 7 | rekap data anggota |
| `backup-penilaian.json` | 0 (tetapi dibaca scanner) | backup nilai ASA |
| `participant-provisioning-*`, `seed-*` | 0 (tetapi dibaca scanner) | data provisioning/seed |

Tindakan:

- Menambahkan `.graphifyignore` di root: dokumen identitas, backup, provisioning, seed, ekspor CSV/XLSX/DOCX/PDF/ZIP, QR peserta, `.opencode/`, `dist/`, `build/`, `.dart_tool/`, `coverage/`.
- Rebuild penuh `--code-only`, bukan incremental, agar node lama dari berkas yang kini dikecualikan benar-benar dihapus.
- Hasil: **1.959 node dari 195 berkas dihapus/dikecualikan**; verifikasi ulang menemukan **0** `source_file` berisi pola PII.

Catatan tindak lanjut: `ACCOUNTS.md`, `LAPORAN_DATA_ANGGOTA.md`, `backup-penilaian.json`, CSV/XLSX provisioning, dan seed report **masih tracked di Git**. Graphify kini aman, tetapi pemilik repo perlu meninjau eksposurnya (lihat §6 F1b).

### 2.3 Metrik sebelum/sesudah

| Metrik | Sebelum sanitasi | Sesudah sanitasi |
|---|---:|---:|
| Node | 4.383 | **2.380** |
| Edge | 5.089 | **2.792** |
| Komunitas | 324 | **194** |
| `source_file` unik | 400+ (termasuk 1.643 node `.md` skill) | **178** |
| Node SQL | 78 | **77** (23 migrasi + `seed.sql`) |
| Node `mobile/lib` | 803 Dart (seluruh repo) | **697 node / 27 file** |
| Node `src/` | 632 Vue | **674 node / 59 file** |

Node dokumen yang tersisa (29 berkas, tanpa PII) adalah sisa indeks dokumen lama; ekstraksi dokumen baru tidak dilakukan karena tidak ada backend LLM. Graph ini karena itu **code-centric**, sesuai kebutuhan dependency sprint.

### 2.4 Verifikasi cakupan terhadap source

Skrip pembanding menghitung seluruh file kode pada direktori scope:

```text
code files on disk (scoped): 133 | in graph: 133 | missing: 0
SQL in graph: 24  (23 migrasi + supabase/seed.sql)
```

File kunci terverifikasi ada di graph:

- `src/router/index.js`
- `src/components/layout/BottomNav.vue`
- `src/composables/useQrScanner.js`, `useQuran.js`
- `mobile/lib/main.dart`, `mobile/lib/app/app.dart`
- `mobile/lib/core/auth/session.dart`, `core/config/app_config.dart`
- `mobile/lib/features/study/quran_page.dart`, `features/attendance/meeting_page.dart`
- `supabase/migrations/20261201100000_fix_sync_murabbi_search_path.sql`

Graph dibangun dari `d3d447c` dengan working tree berisi perubahan sesi paralel; karena itu graph mencerminkan source aktual, bukan hanya commit.

### 2.5 Query dependency yang dijalankan

| Query | Hasil | Verifikasi source |
|---|---|---|
| `scanner camera token attendance meeting` | 131 node; hub `meeting_controller.dart`, `ScanAbsenView.vue`, `cameraStarted`, `scannerVisible` | `useQrScanner.js` (cooldown 3 dtk), `meeting_controller.dart`, `ScanAbsenView.vue` |
| `quran surah audio bookmark cache` | 164 node; hub `quran_page.dart`, `_SurahPage`, `BacaSuratView.vue`, `quran_bookmarks`, `profiles` | `QuranContent.load`, `useQuran.js` (`equran.id/api/v2`), `quran_bookmarks` |
| `role redirect router profile status group` | 103 node; hub `src/router/index.js:233`, `Role`, `session.dart`, `operations.dart` | Guard `beforeEach`, `Role.member/mentor/operator`, `SessionPhase` |
| `get_profile_by_token` (audit sebelumnya) | 14 node; `profiles`, `groups`, `sessions`, `attendances` | `20261201091000_harden_profile_and_attendance.sql` |

### 2.6 Keterbatasan graph

1. Node dokumen tidak diperbarui (tanpa LLM); keputusan sprint tetap merujuk dokumen langsung.
2. Label SQL lama memakai `calculate_penilaian()`, versi baru `public.calculate_penilaian()`; keduanya dapat menjadi node berbeda. Selalu cocokkan `source_file` + baris.
3. Node isolated tetap ada (import builtin, dokumen); bukan indikasi bug aplikasi.
4. Graph diabaikan Git dan tidak boleh dijadikan artefak rilis.

---

## 3. Arsitektur aktual dan dependency map

### 3.1 Web (Vue 3)

| Modul | Bukti source | Catatan untuk Tahfidz |
|---|---|---|
| Routing | `src/router/index.js` — 38 route, lazy import, `meta.requiresAuth`, `meta.role` | Tambah route lazy dengan `meta.role`; jangan ubah `redirectMap` |
| Guard | `beforeEach`: tunggu `authStore.loading`, cek `user`, `profile`, `pending` → `/pending`, `nonaktif` → signOut + `/login` | Backend tetap otoritas; guard hanya navigasi |
| Navigasi | `src/components/layout/BottomNav.vue` — menu `user` 5, `admin` 5, `super_admin` 10 item | 10 item sudah padat di 320 px; butuh entri non-tab/submenu |
| Auth | `src/stores/authStore.js`, `composables/useAuth.js`, `lib/supabase.js` | Pakai ulang; jangan ubah kontrak sesi |
| Scanner | `src/composables/useQrScanner.js` — `Html5Qrcode`, cooldown 3000 ms, state `scannedToken` bersama | Buat instance/parser Tahfidz terpisah; payload `halaqah:tahfidz:v1:` |
| Quran | `useQuran.js` (`https://equran.id/api/v2`), `stores/quranStore.js`, `views/user/quran/BacaSuratView.vue` | Pakai ulang konten; jangan menimpa bookmark/route |
| Export | `xlsx`, `jspdf`, `jspdf-autotable`, `chart.js` | Pola laporan Tahfidz mengikuti yang ada |
| Flag | Tidak ada flag web; hanya `VITE_SUPABASE_*` | Klien harus menangani `CONTRACT_UNAVAILABLE`/`FEATURE_DISABLED` |

### 3.2 Flutter (Riverpod + GoRouter)

| Modul | Bukti source | Catatan untuk Tahfidz |
|---|---|---|
| Role | `core/auth/session.dart` — `Role.member('user','/anggota')`, `mentor('admin','/mentor')`, `operator('super_admin','/pengelola')` | Jangan tambah role; kewenangan penguji = assignment |
| Fase sesi | `SessionPhase.checking/signedOut/unavailable/pending/inactive/active` | Fitur baru harus fail-closed pada `unavailable` |
| Routing | `app/app.dart` — `_attendanceRoutes`, `_operationsRoutes`, `_studyRoutes`, `_activeDestination` | Section baru wajib masuk allowlist; jika tidak, redirect ke `role.home` |
| Shell | `RoleShell`, `_StudyNavigator` (nested Navigator) | Ikuti pola; jangan ubah tab existing |
| DI | `main.dart` — override `authRepositoryProvider`, `studyProvider`, `operationsRepositoryProvider`, `attendanceRepositoryProvider` | Tambah provider Tahfidz nullable seperti `studyProvider`; jangan buat client Supabase baru |
| Flag | Build-time `ALLOW_WORSHIP_MONITORING`, `ALLOW_ASA_ACCESS`, `ALLOW_REPORTS`, `ALLOW_ATTENDANCE_WRITES`, `ALLOW_OPERATIONS_WRITES`, `ALLOW_SIGNUP`, `ALLOW_EMAIL_CHANGE` | Flag runtime backend adalah otoritas; build flag hanya lapisan tambahan |
| Quran | `features/study/quran_page.dart` — `QuranContent` injectable, cache 1 hari, timeout 7 dtk, `_SurahPage` privat | Gunakan `QuranContent.load`; jangan membuka widget privat |
| Scanner | `mobile_scanner`; `features/attendance/meeting_page.dart`, `member_qr_page.dart` | Reuse pola permission/lifecycle; jangan lewat `AttendanceRepository` |
| Test | `mobile/test/*` — 53 lulus, 4 skip | Tambah fixture + fake repository, bukan Supabase nyata |

### 3.3 Supabase

| Aspek | Kondisi aktual |
|---|---|
| Migrasi | 23 file, urut `00001`–`00015`, `20260918*` (3), `20261201*` (5) |
| Tabel | 9: `groups`, `profiles`, `sessions`, `attendances`, `quran_bookmarks`, `daily_worship_logs`, `notes`, `asa_settings`, `penilaian_asa` |
| View | `public.penilaian_user_view` (`security_barrier`, proyeksi 2 skor) |
| RLS | 9/9 tabel `enable row level security`; 46 policy |
| Fungsi | 32 deklarasi `SECURITY DEFINER`; migrasi terbaru schema-qualified + `search_path` terkunci |
| Realtime | Publikasi `sessions`, `attendances`, `daily_worship_logs`; klien mobile berlangganan `sessions`/`attendances` dan `daily_worship_logs` |
| Edge | `admin-create-user` — verifikasi JWT pemanggil, buat akun `email_confirm: true`, rollback dengan `auth.admin.deleteUser` |
| Seed | File seed bawaan dikecualikan dari refresh Graphify dan baseline pengujian Sprint 00. |

### 3.4 Invariant otorisasi yang harus dipertahankan

1. **Actor dari JWT** (`auth.uid()`), bukan dari payload klien; backend cek `status_akun='aktif'`.
2. **Scope grup live**: `profiles.group_id` + `groups.murabbi_id`; riwayat memakai snapshot tetapi akses memakai kondisi saat ini.
3. **QR absensi persisten** (`profiles.qr_token`) dan lookup via `get_profile_by_token`; Tahfidz wajib token acak sementara, hash di DB, TTL server, namespace berbeda.
4. **Absensi** dijaga trigger: sesi terbuka, `scanned_by = auth.uid()`, peserta satu grup, unik `(session_id,user_id)`.
5. **ASA** dipisah total: jangan menulis `penilaian_asa`, `asa_settings`, atau `penilaian_user_view` dari modul Tahfidz.
6. **Amalan & bookmark** adalah data mandiri; posisi latihan Tahfidz tidak boleh menulis `daily_worship_logs`/`quran_bookmarks`.
7. **Grants/RLS**: semua tabel baru wajib RLS pada migration yang sama; RPC `SECURITY DEFINER` hanya bila perlu, schema-qualified, `search_path` terkunci, EXECUTE eksplisit.

### 3.5 Lifecycle data

| Jalur | Perilaku aktual | Dampak Tahfidz |
|---|---|---|
| Hapus akun | `auth.users` → `profiles` `ON DELETE CASCADE`; tetapi `attendances.user_id`, `notes.user_id`, `quran_bookmarks.user_id`, `penilaian_asa.user_id` memakai FK **tanpa** `ON DELETE` | Baris Tahfidz **wajib** `ON DELETE SET NULL/CASCADE`; jangan menambah FK NO ACTION |
| Hapus grup | `delete_group_safely` menolak jika ada `sessions`; `p_detach_members` melepas profil | FK restriktif dari `tahfidz_*` ke `groups` akan memblokir hapus grup; gunakan UUID logis atau `ON DELETE CASCADE` |
| Ganti Murabbi | `set_group_mentor`/`save_group_with_mentor` + trigger satu Murabbi per grup | Scope monitoring harus membaca assignment live, bukan snapshot |
| Pindah anggota | `profiles.group_id` berubah; histori absensi tetap | Histori Tahfidz pribadi tetap; akses Murabbi lama dicabut |

---

## 4. Titik integrasi Tahfidz dan risiko regresi

| # | Area | File/simbol existing | Perubahan yang direncanakan | Risiko | Mitigasi/uji |
|---|---|---|---|---|---|
| I1 | Route web | `src/router/index.js` | Daftar route lazy `meta.role` | Redirect map/guard berubah | Uji URL langsung tiap role, pending, nonaktif (E01–E02) |
| I2 | Navigasi web | `src/components/layout/BottomNav.vue` | Entri Tahfidz | Overflow 320 px (super_admin 10 item) | Entri kartu/submenu, bukan tab baru; uji 320 px |
| I3 | Scanner web | `src/composables/useQrScanner.js` | Parser Tahfidz + instance terpisah | Cooldown global 3 dtk menelan scan; state `scannedToken` bocor antar-fitur | Instance baru; uji scan absensi ↔ Tahfidz (S05) |
| I4 | Reader web | `useQuran.js`, `quranStore.js`, `BacaSuratView.vue` | Konteks latihan Tahfidz | Bookmark/route/playback rusak | Jangan ubah store global; uji E12/F05 |
| I5 | Route mobile | `app/app.dart` `_activeDestination`, `_studyRoutes` | Section `tahfidz` | Deep link jatuh ke home; back navigation rusak | Tambah allowlist + uji deep link/back (E15) |
| I6 | DI mobile | `main.dart` | Provider repository Tahfidz | Mengganti/menimpa provider existing | Provider nullable + override di test |
| I7 | Reader mobile | `quran_page.dart` `QuranContent`, `_SurahPage` | Reader latihan terpisah | Refactor widget privat | Pakai `QuranContent.load`; uji audio/bookmark/cache |
| I8 | Scanner mobile | `meeting_page.dart`, `member_qr_page.dart` | Wrapper QR Tahfidz | Kamera tidak dispose; tabrakan repository absensi | Dispose on pause/exit; jalur RPC terpisah (F27) |
| I9 | DB scope | `profiles`, `groups` | Baca identitas/scope | Membuka SELECT profil global | RPC proyeksi minimum; tanpa policy baru yang melebar (S02/S15) |
| I10 | Hapus grup | `delete_group_safely` | Referensi `tahfidz_pilot_groups` | FK memblokir hapus grup | UUID logis/`ON DELETE CASCADE`; uji E08 |
| I11 | Hapus akun | `auth.admin.deleteUser` → `profiles` | FK `reciter_id`/`listener_id` | FK NO ACTION memblokir delete | `ON DELETE SET NULL`; uji E09/F29 |
| I12 | Realtime | publikasi 3 tabel | Opsional event sesi | Event dipakai sebagai otorisasi; channel bocor | Refetch snapshot; channel scoped + cleanup (S20) |
| I13 | Flag | build-time `ALLOW_*` | `tahfidz_config` + capability | Klien lama crash bila RPC belum ada | Fail-closed `CONTRACT_UNAVAILABLE`; uji E16–E17 |
| I14 | Laporan | `xlsx`/`jspdf`, `LaporanView.vue`, `report.dart` | Ekspor Tahfidz | Formula injection/PII | Pola existing + sanitasi sel (S16) |
| I15 | Test | `mobile/tool/*`, `mobile/test/*` | Fixture + replay Tahfidz | Klaim tes tanpa environment | Ikuti pola PGlite/playwright; catat skip |

---

## 5. Baseline testing

Environment: Windows, Node 26.13.1, Flutter 3.50.1 stable, tanpa Docker/WSL, tanpa perangkat Android/iOS, PGlite dipasang di direktori temp (bukan repo).

| # | Perintah | Hasil | Catatan |
|---|---|---|---|
| T1 | `npm run build` | **PASS** | Vite selesai 2,63 dtk; tidak ada error |
| T2 | `dart format --output=none --set-exit-if-changed lib test` | **PASS** | 36 file, 0 berubah |
| T3 | `flutter analyze` | **PASS** | `No issues found!` (8,7 dtk) |
| T4 | `flutter test` | **PASS** | **53 lulus, 4 skip**, ±15 dtk |
| T5 | `node mobile/tool/replay_study.mjs <pglite>` | **PASS** | `Sprint 04 policy replay passed`; notes/amalan/bookmark + revision trigger |
| T6 | `node mobile/tool/replay_contract.mjs <pglite>` | **PASS** | Replay 23 migrasi berurutan; RLS, view, publikasi Realtime |
| T7 | `node mobile/tool/replay_asa.mjs` | **PASS** | Grading ASA murni |
| T8 | `node mobile/tool/verify_operations_edge.mjs` | **PASS** | Otorisasi Edge, detach, proyeksi minimum, rollback |
| T9 | `node mobile/tool/qr_roundtrip.mjs <deps> <png>` | **SKIPPED** | Butuh `pngjs`, `@zxing/library`, dan PNG ekspor Flutter |
| T10 | `node mobile/tool/smoke_web_fixture.mjs <playwright>` | **SKIPPED** | Butuh `playwright-core` + dev server 5189 |
| T11 | `node mobile/tool/smoke_operations_web.mjs <playwright>` | **SKIPPED** | Butuh `playwright-core` + browser |
| T12 | `node mobile/tool/smoke_staging_report.mjs ...` | **SKIPPED** | Butuh staging + Playwright + Flutter + Python PDF; Sprint 00 tidak melakukan mutasi staging |
| T13 | 83 pemeriksaan Data API staging | **NOT RE-RUN** | Bukti 1 Des 2026 tercatat 83/83; fixture sudah dibersihkan |

Alasan skip 4 tes Flutter (bukan kegagalan):

- 3 tes di `operations_shared_test.dart` bergantung fase harness (`phase != 'before_web'` / `'after_web'`).
- 1 tes di `staging_report_test.dart` memerlukan `STAGING_OUTPUT`.

Catatan: repo web tidak memiliki script test otomatis di `package.json`; baseline web adalah build + smoke manual. Ini bukan regresi baru.

---

## 6. Temuan, risiko, dan keputusan

| ID | Tingkat | Temuan | Bukti | Tindakan |
|---|---|---|---|---|
| F1a | **Tinggi (sudah diperbaiki)** | Graph memuat node dokumen identitas peserta dan membaca backup/provisioning/seed | 59 node PII sebelum rebuild; 0 setelah sanitasi | `.graphifyignore` + rebuild penuh; hook kini menghormati ignore |
| F1b | **Tinggi (perlu keputusan pemilik)** | Dokumen/ekspor PII masih tracked di Git (`ACCOUNTS.md`, `LAPORAN_DATA_ANGGOTA.md`, `backup-penilaian.json`, CSV/XLSX, provisioning, seed report) | `git ls-files` menunjukkan tracked | Jangan dipakai fixture; pemilik meninjau eksposur/rotasi; jangan hapus histori tanpa persetujuan |
| F2 | Sedang | Tidak ada API key LLM; graph hanya code-centric dan node dokumen lama | `--code-only`; 29 `.md` sisa | Dokumentasikan; sprint merujuk dokumen langsung |
| F3 | **Tinggi (pre-existing)** | Hapus akun dengan histori kemungkinan gagal: `attendances.user_id` dkk. FK NO ACTION; Edge Function hanya `deleteUser` untuk rollback | `00001_init.sql`, `00006_new_modules.sql`, `00013_penilaian_asa.sql` | Tahfidz wajib `ON DELETE SET NULL/CASCADE`; uji E09/F29; keputusan kebijakan retensi |
| F4 | Sedang (pre-existing + desain baru) | `delete_group_safely` hanya memeriksa `sessions`; FK restriktif Tahfidz akan memblokir hapus grup | `20261201092000_atomic_group_operations.sql` | Gunakan UUID logis atau `ON DELETE CASCADE`; uji E08 |
| F5 | Sedang | `BottomNav` super_admin sudah 10 item; menambah tab merusak layout mobile | `BottomNav.vue` `menuMap` | Entri non-tab/submenu; uji 320 px |
| F6 | Sedang | `_activeDestination` hanya mengizinkan section terdaftar; deep link Tahfidz bisa jatuh ke home | `app.dart` | Tambah allowlist + uji deep link/back |
| F7 | Sedang | Tidak ada flag runtime; web tanpa flag; mobile hanya build-time | `main.dart`, `.env` web | Sprint 01: `tahfidz_config` + capability; klien fail-closed |
| F8 | Rendah | `useQrScanner` memakai cooldown global dan state bersama | `useQrScanner.js` | Instance/parser terpisah; namespace token |
| F9 | Rendah | `supabase/seed.sql` memuat kredensial sintetis tracked | `seed.sql` | Bukan PII; hindari pemakaian produksi; pemilik meninjau |
| F10 | Info | `docs-tahfidz.zip` (41 KB) untracked, duplikat folder docs | `git status` | Hapus sebelum commit dokumen |
| F11 | Info | `.gitattributes` dari hook Graphify tidak efektif karena `graphify-out` di-ignore | `.gitattributes` | Biarkan atau hapus; tidak memengaruhi kode |
| F12 | Info | `sync_murabbi_group` pernah gagal `42P01`; sudah diperbaiki | `20261201100000_fix_sync_murabbi_search_path.sql` | Pertahankan; jangan edit migrasi terapan |

### Keputusan Sprint 00

1. Graphify dijalankan **lokal, code-only, tanpa provider eksternal**; artefak tidak di-commit.
2. Sanitasi PII adalah prasyarat, bukan opsional; `.graphifyignore` menjadi bagian konfigurasi repo.
3. Tidak ada perubahan pada 23 migrasi, tabel, RLS, RPC, auth, absensi, ASA, amalan, reader, catatan, atau bookmark.
4. Perubahan lokal sesi paralel (`docs-mobile/STAGING-HANDOFF.md`, `mobile/tool/verify_operations_edge.mjs`) **tidak disentuh**.
5. Baseline `main` = `d3d447c`; branch fitur Tahfidz dibuat saat Sprint 01 disetujui.

---

## 7. Kesiapan Sprint 01

Prasyarat teknis terpenuhi:

- [x] Migration terakhir terverifikasi: `20261201100000_fix_sync_murabbi_search_path.sql`; replay 23 migrasi lulus.
- [x] RLS 9/9 tabel; pola grants/`SECURITY DEFINER` terbaru dapat diikuti.
- [x] Graph code-centric 133/133 file, siap query dependency.
- [x] Baseline test hijau; kegagalan/skip terdokumentasi.
- [x] Titik integrasi web, Flutter, dan Supabase terpetakan.

Pekerjaan Sprint 01 yang disarankan (belum dikerjakan):

1. Migration aditif bertimestamp setelah `20261201100000` (mis. `20261202090000_tahfidz_foundation.sql`) berisi `tahfidz_config` singleton (default off), `tahfidz_pilot_groups` (UUID logis/`ON DELETE CASCADE`), metadata kanonis `tahfidz_quran_ayah`, dan RPC capability; RLS/grants dalam migration yang sama.
2. Seed metadata saja (114 surah, 30 juz, versi dataset), tanpa data peserta.
3. Fixture kontrak bersama (`mobile/tool/tahfidz_fixture.json`) + replay PGlite untuk akses negatif anon/pending/nonaktif, pilot vs nonpilot, flag off.
4. Graphify update setelah migration + query area baru; bandingkan edge tak diharapkan ke tabel existing.
5. Keputusan pemilik sebelum implementasi: kebijakan retensi/hapus akun (F3), strategi referensi grup (F4), dan penanganan berkas PII tracked (F1b).

---

## 8. Format laporan sprint

```text
Sprint / HEAD awal dan akhir: 00 / d3d447c -> d3d447c (tanpa commit source; working tree sesi paralel tetap)
Graphify: 0.9.32, code-only, sanitasi .graphifyignore, sebelum 4383/5089/324 -> sesudah 2380/2792/194,
          133/133 file kode, 0 PII, query scanner/quran/role, status OK (docs semantic: tidak tersedia)
Implementasi & file yang berubah: .graphifyignore (baru), docs-tahfidz/SPRINT-00-AUDIT.md (baru),
          docs-mobile/SYSTEM-AUDIT.md (rujukan snapshot), docs-tahfidz/SYSTEM-AUDIT.md (tautan laporan)
Kontrak database/wire yang berubah: tidak ada
Tes dijalankan: npm run build PASS; dart format PASS; flutter analyze PASS; flutter test 53 PASS/4 SKIP;
          replay_study PASS; replay_contract PASS; replay_asa PASS; verify_operations_edge PASS;
          qr_roundtrip/smoke_web/smoke_operations/smoke_staging SKIP (dependency/browser/staging)
Regresi existing / security: tidak ada perubahan source; temuan F3/F4 adalah risiko pre-existing
Risiko, blocker, keputusan yang berubah: F1b (PII tracked), F3 (hapus akun), F4 (FK grup),
          F7 (flag runtime belum ada); tidak ada blocker untuk Sprint 01
Saran langkah berikutnya: setujui branch fitur + Sprint 01 foundation (config, metadata Quran, capability)
```

## 9. Verifikasi ulang checkout dan acceptance Sprint 00

**2 Desember 2026, sekitar 09.33 WIB.** `main` di `d3d447ce`, satu commit di depan `origin/main` saat diperiksa. Selisih dari baseline rancangan `e6cf1c7` hanya perubahan rujukan audit mobile. Working tree sudah berisi perubahan di `docs-mobile/STAGING-HANDOFF.md`, `docs-mobile/SYSTEM-AUDIT.md`, `mobile/tool/verify_operations_edge.mjs`, serta `.gitattributes`, `.graphifyignore`, folder `docs-tahfidz/` dan arsip dokumentasi yang belum dilacak. Perubahan tersebut dipertahankan. Baseline Edge menguji versi working tree. Sprint ini menambah bukti di dokumen Tahfidz dan menyimpan artefak graf lokal.

### Snapshot aman yang diverifikasi

Graphify 0.9.32 dijalankan di direktori sementara berisi **136 file allowlist** dari checkout. Scope meliputi `src/`, `mobile/lib/`, `mobile/test/`, skrip fixture `mobile/tool/`, 23 migrasi SQL, source Edge, dan konfigurasi aplikasi terbatas. `scripts/` operasional, `supabase/seed.sql`, file konfigurasi lokal, dokumen identitas, backup, arsip, aset biner, cache, dan Git internals tidak disalin. Tidak ada ekstraksi melalui provider eksternal.

`graphify extract . --code-only --max-workers 4` lalu `graphify cluster-only .` menghasilkan **1.866 node, 2.251 edge, 132 komunitas**. Manifest dan atribut `source_file` masing-masing memuat **134 path**, seluruhnya lolos allowlist dan mencakup **23 migrasi**. Dua file kandidat tidak masuk graf karena klasifikasi/ekstensi. Snapshot lama di root `graphify-out` memuat 2.380 node, 2.792 edge, dan 194 komunitas. Perbedaan angka berasal dari scope pemindaian dan corpus yang berbeda. Snapshot terverifikasi disimpan di `graphify-out/2026-12-02-sprint-00-verified/` dan dipakai dengan `--graph graphify-out/2026-12-02-sprint-00-verified/graph.json`.

| Kueri Graphify | Verifikasi terhadap source aktif dan implikasi |
|---|---|
| `authStore SessionController profiles approve_user` | `src/router/index.js` memakai status dan tiga role existing. `mobile/lib/app/app.dart` memakai fase sesi dan allowlist tujuan role. `mobile/lib/main.dart` memasang repository lewat `ProviderScope`. Graphify menemukan definisi awal `approve_user`; migrasi `20261201091000` memberi definisi efektif dan mewajibkan Super Admin aktif. Gunakan kontrak sesi dan DI existing, tambah route/capability secara aditif. |
| `useQrScanner get_profile_by_token MeetingController attendances` | `src/composables/useQrScanner.js` menyimpan state per pemanggilan composable. Cooldown 3 detik berlaku untuk payload sama pada instance tersebut. `supabase_attendance_repository.dart` memanggil RPC QR absensi; kebijakan efektif ada di `20261201091000`. Tahfidz berbagi antarmuka kamera, dengan lifecycle, parser, namespace QR, dan RPC sendiri. |
| `QuranContent useQuran quran_bookmarks` | `useQuran.js` dan `quran_page.dart` memakai eQuran v2; reader mengacu ke `nomorAyat`. Bookmark memakai tabel privat, sedangkan cache mobile menyimpan konten publik. Canonical mapping juz perlu validasi terpisah. Posisi latihan dan audio Tahfidz harus memiliki state sendiri. |
| `calculate_penilaian daily_worship_logs LaporanView` | `20261201090000` menghitung ASA dari absensi dan amalan, termasuk `bacaan_quran`. `LaporanView.vue` serta laporan Flutter membaca sesi dan absen. Ekspor Tahfidz dapat memakai pola encoder yang sama. Setoran tidak menjadi input skor atau laporan existing. |
| `delete_group_safely set_group_mentor admin-create-user` | `KelolaKelompokView.vue` memanggil RPC atomik di `20261201092000`, yang menolak penghapusan grup bersesi. `admin-create-user/index.ts` memakai `deleteUser` untuk rollback pembuatan yang gagal. Katalog staging mengonfirmasi `profiles → auth.users` memakai CASCADE, sementara rujukan dari sesi, absensi, catatan, bookmark, amalan dan ASA ke profil memakai NO ACTION. Retensi histori Tahfidz dan scope setelah perpindahan kelompok harus diuji secara eksplisit. |
| `sw.js manifest.json _activeDestination ProviderScope` | Registrasi PWA ada di `src/main.js`, refresh route mengikuti SPA rewrite `vercel.json`, sedangkan Flutter memvalidasi section lewat `_activeDestination`. `public/sw.js` melewati request non-GET dan hostname yang memuat `supabase`; GET privat dari proxy/custom domain perlu verifikasi sebelum dipakai. Uji deep link lintas role, update worker dan cache logout. |

Graphify menemukan deklarasi awal SQL dan simbol yang namanya mirip. Urutan migrasi, SQL body, grants dan pengujian diperlukan untuk menetapkan perilaku efektif. Referensi utama untuk perubahan berikutnya adalah [peta integrasi](INTEGRATION-MAP.md) dan [kontrak database](DATABASE-CONTRACT.md).

### Baseline yang dijalankan ulang

| Cakupan | Hasil aktual |
|---|---|
| `npm run build` | Lulus. Vite 8.1.4 memproses 397 modul. |
| Dart format, `flutter analyze --no-pub`, `flutter test --no-pub` | Lulus. 36 file sudah berformat, analyzer bersih, **53 lulus dan 4 dilewati** pada run standar. Tiga tes fixture operasional lulus lewat fase harness terpisah. |
| PGlite `replay_contract.mjs` dan `replay_study.mjs` | Lulus. 23 migrasi, termasuk upgrade dari pengaturan ASA lama, privasi catatan/amalan/bookmark, scope QR, histori setelah pindah kelompok, dan operasi grup atomik. `replay_asa.mjs` dan harness Edge lokal juga keluar dengan kode 0. |
| Chromium `smoke_web_fixture.mjs` | Lulus. Login NIM/email, guest/pending/aktif, persetujuan, lintas role, dan dua respons signup sintetis. |
| Flutter → `smoke_operations_web.mjs` → Flutter | Lulus. Tiga tes integrasi Flutter dalam dua fase. Web membaca assignment Flutter dan sesi yang sama, lalu Flutter melihat perubahan web. Chromium juga menguji proyeksi ASA peserta, draf amalan lintas tanggal, dan laporan 1.000 baris dengan ekspor XLSX/PDF. |
| PNG QR Flutter → ZXing dan QR web → ZXing | Lulus. Tujuh tes kehadiran dengan fixture PNG. Kedua klien menghasilkan payload sintetis yang sama. |
| Chromium PWA di loopback | Lulus untuk registrasi worker, reload dengan worker aktif, cache aset, dan redirect dari URL langsung. Upgrade cache lintas deployment dan offline end-to-end masih terbuka. |
| Supabase staging read-only | 23 versi migrasi lokal/staging cocok dan 9/9 tabel publik memakai RLS. Publikasi berisi `attendances`, `daily_worship_logs`, dan `sessions`. `pgcrypto` 1.3 tersedia. FK dicek melalui katalog, tanpa membaca baris peserta. |
| Pending | Pemeriksaan Data API staging 83/83 dan paritas ekspor live adalah bukti terdahulu. Keduanya tidak dijalankan ulang. Uji fisik kamera/audio/share, email PKCE, serta distribusi tetap di luar baseline ini. |

### Risiko yang perlu dibawa ke implementasi

1. **Lifecycle akun dan grup.** Larangan FK restriktif berlaku juga pada penguji, pilot, audit dan progress. Untuk sejarah sesi, pisahkan snapshot kelompok dari otorisasi kelompok saat ini. Uji penghapusan grup dengan dan tanpa sesi, akun dengan histori existing, serta perpindahan kelompok di tengah sesi Tahfidz. Retensi bukti final setelah akun dihapus perlu ditegaskan sebelum implementasi cleanup.
2. **Dua kontrol rollout.** `pilot_only=true` membutuhkan grup pilot yang valid. Profil tanpa grup tidak mendapat akses pilot melalui aturan grup. Dukungan latihan pribadi tanpa grup harus berasal dari kebijakan capability yang eksplisit. Uji kombinasi tersebut bersama anon, pending, nonaktif, role salah, flag off, dan RPC belum tersedia.
3. **Metadata ayat.** Sebelum seed Sprint 01, cocokkan dataset dan versi dengan nomor ayat eQuran di kedua klien, terutama batas juz yang memotong surah. Contoh split-boundary dan hasil per surah perlu tersimpan dalam fixture bersama.
4. **Privasi dan cache.** Pertahankan data latihan privat dan response pairing di luar cache publik, ekspor dan telemetry. Gunakan proyeksi RPC minimal untuk pasangan dan monitoring. Nama file berisiko yang sudah tercatat di audit awal tetap berada di luar Graphify dan fixture.

**Acceptance Sprint 00 terpenuhi.** Baseline checkout, graf tersanitasi, cross-check source/SQL, hasil pengujian, dan risiko integrasi sudah tersedia. Paket aplikasi, skema Supabase, data, dan konfigurasi deployment tidak berubah pada sprint ini.
