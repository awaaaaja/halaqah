# Sprint 13 Tahfidz | Pilot rollout dan recovery

**2 Desember 2026 WIB.** Release candidate disiapkan dari `main` @ `42bedb4` dengan perubahan Sprint 08-13. Staging `svuncbjrchcqjxelvgpp` kini memuat **33/33 migrasi** dan **nol migrasi tertunda**. Flag Tahfidz di staging sudah dikembalikan ke **off**; belum ada grup pilot yang diaktifkan. Tidak ada deployment production, tidak ada perubahan data ireversibel, dan project production `wyspiveirsbvvbhajglc` tidak disentuh. [Kontrak database](DATABASE-CONTRACT.md) · [Matriks regresi](REGRESSION-TEST.md) · [Bukti Sprint 12](SPRINT-12-VERIFICATION.md) · [Rencana rilis](RELEASE-ROLLBACK.md)

## Status rilis

| Item | Status | Catatan |
|---|---|---|
| Release candidate | **Siap untuk review** | Additive schema, flag off, klien lama tetap kompatibel. |
| Migrasi staging | **33/33 diterapkan** | `20261202170000` analytics dan `20261202180000` hardening baru diterapkan. |
| Migrasi tertunda | **Tidak ada** | Dry run `upToDate:true`, daftar kosong. |
| Flag backend | **Off** | `enabled=false`, `pairing=false`, `exam=false`, `pilot_only=true`, 0 grup pilot. |
| Pilot nyata | **Belum dijalankan** | Menunggu release owner, grup pilot yang disetujui, dan window. Cohort hanya diuji sintetis di replay. |
| Deployment production | **Tidak dilakukan** | Butuh persetujuan eksplisit dan backup/PITR yang terverifikasi. |
| Backup/PITR staging | **Tidak memadai untuk produksi** | `pitr_enabled=false`, daftar physical backup kosong, dump lokal butuh Docker. |
| Perangkat fisik | **Belum diuji** | Kamera/audio/lock/resume Android/iPhone tetap pending dari Sprint 12. |

## Environment, revision, dan versi

| Komponen | Nilai |
|---|---|
| Revision | `42bedb4d5c1d76439b76f52c7dd498d0cce6337d` (`main`) + perubahan Tahfidz Sprint 08-13 pada commit ini |
| Staging | `svuncbjrchcqjxelvgpp` (`halaqah-prototype`), region `ap-northeast-1` |
| Production | `wyspiveirsbvvbhajglc` — **tidak disentuh** |
| Node / npm | `26.13.1` / `11.20.0` |
| Web | Vue `3.5.39`, Vite `8.1.4`, `@supabase/supabase-js` `2.110.2`, package version `0.0.0` |
| Flutter | `3.50.1` stable, Dart SDK `>=3.14.0 <4.0.0`, `pubspec` `0.1.0+1` |
| Supabase CLI | `3.4.0` |
| Graphify | `0.9.32`, code-only sanitized |
| APK staging acuan | `0.1.3` build `2005`, ARM64, SHA-256 `AF3ADA2DFD9BDCBD7F7D597949F3783633BF66276A60BED98ED8B2883E1580AB` (tidak dibangun ulang pada sprint ini) |

Catatan environment: Docker tidak tersedia, sehingga `supabase start`, database lokal bersih, dan `supabase db dump` tidak dapat dijalankan. Replay memakai PGlite 33 migrasi asli. Perangkat Android/iPhone tidak terhubung; `flutter devices` hanya Windows desktop.

## Migrasi yang diterapkan ke staging

Perintah: `supabase db push --remote=svuncbjrchcqjxelvgpp --skip-vault --yes`

| Versi | Migrasi | Hasil |
|---|---|---|
| `20261202170000` | `tahfidz_analytics.sql` | Diterapkan; `tahfidz_analytics_v1()` ada, grant hanya `authenticated`. |
| `20261202180000` | `harden_baseline_definer_search_path.sql` | Diterapkan; seluruh definer `search_path` terkunci, `handle_new_user()` tidak dapat dieksekusi `anon`. |

Sesudah push:

- `supabase migration list --remote=svuncbjrchcqjxelvgpp` menampilkan 33 versi lokal dan 33 remote, tanpa selisih.
- `supabase db push --dry-run` → `{"upToDate":true,"migrations":[]}`.
- Katalog staging: `migrations=33`, `tahfidz_tables=24`, `tahfidz_rls=24`, `anon_exec=0`, `unlocked_definers=0`, `analytics=1`.

## Flag dan cohort

| Waktu | enabled | pairing | exam | pilot_only | Grup pilot |
|---|---|---|---|---|---|
| Sebelum reset staging | `true` | `true` | `false` | `true` | `0` |
| Sesudah reset rilis | `false` | `false` | `false` | `true` | `0` |

Sebelum reset, flag menyala tetapi tidak ada grup pilot; dengan `pilot_only=true` hanya `super_admin` yang eligible. Reset dilakukan agar baseline release benar-benar off. Reset hanyalah perubahan konfigurasi yang dapat dibalik dan diaudit lewat RPC saat pilot resmi dibuka.

Aktivasi pilot **belum dijalankan** karena belum ada persetujuan owner dan belum ada UUID grup pilot yang disetujui. Jalur yang disiapkan:

1. Super Admin membuka **Monitoring Tahfidz → Pengaturan Tahfidz**.
2. Pilih satu grup pilot, aktifkan **Tahfidz**, **pairing**, dan **batasi ke grup pilot**.
3. Simpan; backend menulis audit `config` dan `updated_at` baru.
4. Pantau capabilities anggota pilot, penyelesaian pairing, error RPC, dan sinyal regresi absensi/ASA.

## Kompatibilitas klien dan release candidate

- Kontrak `tahfidz_get_capabilities_v1()` tetap `contract_version: 1` dengan field yang sama: `enabled`, `can_target`, `can_pair`, `can_exam`, `can_monitor`, `history_readable`.
- Tidak ada field wajib baru pada RPC atau payload. Web dan Flutter versi sebelumnya tetap dapat memakai RPC lama.
- Web build lulus **2,73 detik**; `dist` dihasilkan tanpa error.
- Flutter `analyze` bersih; **70 tes lulus, 5 dilewati**.
- Smoke browser dengan flag off: navigasi Tahfidz/Hafalan disembunyikan, halaman anggota menampilkan “Tahfidz belum aktif untuk akun Anda”, dan halaman monitor menampilkan error terkelola tanpa page error.
- Replay `--clients` menjalankan suite klien Flutter dan regresi; seluruhnya lulus.

## Bukti uji

| ID | Cakupan | Hasil | Bukti |
|---|---|---|---|
| EV-13-01 | Push 2 migrasi ke staging, daftar 33/33, dry run kosong | **PASS** | `%TEMP%/sprint13-staging.log` |
| EV-13-02 | Katalog staging dan flag off | **PASS** | `%TEMP%/sprint13-staging.log` |
| EV-13-03 | Replay 33 migrasi + release rehearsal | **PASS** | `%TEMP%/sprint13-replay.log` |
| EV-13-04 | Parity klien `--clients` | **PASS** | `%TEMP%/sprint13-replay-clients.log` |
| EV-13-05 | Build web, analyze, 70/5 tes Flutter | **PASS** | terminal sesi |
| EV-13-06 | Smoke web flags-off + resilience | **PASS 9 grup** | `%TEMP%/opencode/sprint13-flags-off-smoke.mjs` |
| EV-13-07 | Smoke auth baseline | **PASS 2 rangkaian** | `mobile/tool/smoke_web_fixture.mjs` |
| EV-13-08 | Backup/PITR staging | **GAGAL untuk produksi** | `supabase backups list` |
| EV-13-09 | Forward-fix hardening idempoten | **PASS** | EV-13-03 |
| EV-13-10 | Graphify before/after + snapshot | **PASS** | `graphify-out/2026-12-02-sprint-13-verified/` |

### Kill switch dan history read-only

Replay release membuat satu sesi `in_progress`, lalu mematikan backend:

1. `tahfidz_set_config_v1(... enabled=false, pairing=false ...)` berhasil dan tercatat.
2. Capabilities anggota menjadi `enabled=false`, `can_pair=false`, `can_monitor=false`, tetapi `history_readable=true`.
3. Submit review dan pembuatan sesi baru ditolak (`FORBIDDEN`/`PAIRING_INVALID`/`FEATURE_DISABLED`).
4. Baris sesi tetap `in_progress`; histori tetap dapat dibaca; monitor staf tetap dapat membaca data (read-only).
5. Setelah flag dinyalakan kembali, sesi yang sama dilanjutkan tanpa dibuat ulang, lalu diselesaikan.
6. Flag dimatikan lagi; histori sesi `completed` tetap dapat dibaca dan dashboard tetap tersedia.

### Pilot cohort sintetis

Dengan `pilot_only=true` dan satu grup pilot sintetis:

- Anggota grup pilot: `enabled=true`.
- Anggota di luar grup: `enabled=false`.
- `super_admin`: tetap `enabled=true` (akses global).

Ini adalah simulasi replay, bukan pilot produksi dan bukan bukti penerimaan pengguna nyata.

### Performa indikatif

Monitor PGlite/WASM p50/p95: 100 sesi **7/14 ms**, 1.000 **181/205 ms**, 10.000 **15.074/15.744 ms**; laporan 100 baris **10/11 ms**; lookup selektif **Index Scan**. Angka 10.000 sesi tetap superlinear dan bukan SLA produksi. Ukur ulang di Postgres nyata sebelum membuka lebih dari cohort kecil.

### Catatan exit code replay

Perintah replay berakhir dengan exit code 1 karena PowerShell menganggap `WARN: 10,000-session monitor is superlinear...` di stderr sebagai `NativeCommandError`. Tidak ada `AssertionError`; seluruh suite dan `"migrationCount": 33` lulus. Ini artefak shell, bukan kegagalan tes.

## Rollback dan recovery

### 1. Kill switch segera (reversibel, aman)

```sql
update public.tahfidz_config
   set enabled = false,
       pairing_enabled = false,
       exam_enabled = false,
       updated_at = clock_timestamp()
 where id = 1;
```

Efek: seluruh mutasi Tahfidz ditolak; histori tetap dapat dibaca; tidak ada tabel atau data yang dihapus. Verifikasi dengan `tahfidz_get_capabilities_v1()` sebagai anggota (`enabled=false`) dan percobaan tulis yang gagal.

### 2. Tutup cohort pilot

Gunakan RPC sebagai Super Admin dengan `p_enabled=false`, `p_pairing_enabled=false`, `p_exam_enabled=false`, `p_pilot_ids='{}'`, dan `p_expected_updated_at` terbaru. Jangan menghapus baris `tahfidz_pilot_groups` secara manual kecuali dalam insiden dan dengan persetujuan owner.

### 3. Rollback klien

Deploy ulang build web/Flutter sebelumnya. Schema aditif dan RPC lama tetap kompatibel; tidak perlu menurunkan migrasi. Jika RPC analytics hilang, klien menampilkan state contract-unavailable, bukan crash.

### 4. Forward-fix

- Perbaiki di migrasi baru, lalu `supabase db push --remote=... --dry-run` sebelum push.
- Re-apply migrasi hardening terbukti idempoten di replay; `CREATE OR REPLACE` + `REVOKE` tidak merusak signup atau capabilities.
- Untuk rollback fungsi analytics saja (bukan data):

```sql
drop function if exists public.tahfidz_analytics_v1();
```

- Jangan `drop table`, `truncate`, atau menghapus data peserta. Gunakan `void`/koreksi resmi yang sudah diaudit.

### 5. Backup dan restore

- Staging: `walg_enabled=true`, `pitr_enabled=false`, `backups=[]`, `physical_backup_data={}`.
- `supabase db dump` tidak dapat dijalankan karena Docker tidak tersedia.
- Sebelum upgrade production: ambil snapshot/dump dari dashboard Supabase, simpan di lokasi terkontrol, dan uji restore ke project terpisah. Tanpa itu, production **NO-GO**.
- Restore database hanya sebagai upaya terakhir dengan otorisasi owner, rencana dampak, dan rekonsiliasi data sesudah recovery point.

### 6. Observasi pilot (setelah disetujui)

Pantau minimal 48 jam:

- Login/gagal callback, sesi Realtime, dan error 401/403 yang tidak wajar.
- Pairing dimulai vs selesai, klaim ganda, token kedaluwarsa, dan rate limit.
- Sesi `reviewed`/`completed`, dispute, dan void.
- Regresi absensi/ASA/notes/bookmark; bandingkan laporan web dan Flutter.
- Error ekspor, crash, dan keluhan pengguna.

Hentikan perluasan bila ada kebocoran data, absensi hilang/ganda, atau pengguna masuk role yang salah.

## Graphify

- Sebelum: **3.641 simpul / 4.558 edge / 251 komunitas / 286 file** (snapshot Sprint 12).
- Sesudah update Sprint 13: **3.679 simpul / 4.611 edge / 259 komunitas / 289 file** dan 330 entri manifest. Graphify menandai 30 komunitas berubah nama karena hub-nya berubah; label LLM tetap tidak tersedia, jadi nama komunitas diturunkan dari hub. 13 file konfigurasi/JSON menghasilkan nol node dan tidak masuk graph (bukan source aplikasi).
- Scope sanitized: tanpa PII, kredensial, backup, provisioning, seed, `.env`, `graphify-out`, build, atau cache. Snapshot: `graphify-out/2026-12-02-sprint-13-verified/`.
- Query yang dipakai: `Tahfidz release rehearsal kill switch in-flight session history rollback` dan `Tahfidz capabilities contract version flags off CLI migration`.
- Label semantik LLM tidak tersedia (tanpa API key); edge SQL dan alias `@/` diverifikasi dari source/replay.

## Risiko dan item pending

1. **Pilot nyata belum dijalankan.** Butuh persetujuan owner, UUID grup pilot, dan window observasi. Jangan mengaktifkan flag tanpa itu.
2. **Production belum disentuh.** Deploy, migrasi production, dan pengaturan flag production tetap pending.
3. **Backup/PITR production belum terbukti.** `pitr_enabled=false` dan tidak ada physical backup yang terlihat; wajib snapshot + restore drill sebelum production.
4. **Perangkat fisik belum diuji.** Kamera, audio, permission, lock/resume, dan background Android/iPhone tetap SKIPPED.
5. **Barrier concurrency nyata belum diuji.** S07/S21 hanya sekuensial; perlu dua koneksi Postgres paralel.
6. **Performa 10.000 sesi.** Monitor membangun seluruh scope sebelum pagination; ukur di Postgres dan pertimbangkan push-down filter.
7. **FK baseline `NO ACTION`.** `attendances.user_id`, `notes.user_id`, `quran_bookmarks.user_id`, `penilaian_asa.user_id` dapat menggagalkan hapus akun yang sudah punya baris tersebut.
8. **`get_current_user_role()` masih anon-executable** sesuai desain baseline; hanya mengembalikan `NULL` tanpa JWT.
9. **PII masih tracked di Git.** Perlu keputusan owner dan rotasi bila relevan.
10. **PDF, roundtrip PNG QR, Realtime, dan audio** belum diuji penuh; jangan dianggap PASS.

## Langkah berikutnya

1. Review commit Tahfidz Sprint 08-13; jangan mencampur perubahan sesi paralel pada commit lanjutan.
2. Release owner menetapkan grup pilot dan window; aktifkan lewat RPC/UI, lalu jalankan observasi 48 jam.
3. Ambil snapshot/dump production, uji restore, lalu ajukan deployment production dengan approval eksplisit.
4. Setelah pilot, ulangi katalog grant/RLS, 83-check Data API, smoke web/Flutter, dan uji perangkat fisik.
5. Putuskan remediasi PII dan FK baseline sebelum rilis luas.
