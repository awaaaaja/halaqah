# REGRESSION TEST | Halaqah + Tahfidz

Rencana pengujian dan acceptance, bukan hasil pengujian. Setiap test dicatat PASS/FAIL/SKIPPED dengan commit, environment, build, command, fixture dan bukti yang telah disanitasi. Jangan menandai PASS hanya dari code review. Baseline dokumentasi staging 1 Desember 2026 menyebut 83/83 Data API checks; jalankan ulang baseline bila environment tersedia. Jangan menggunakan akun/data asli untuk test.

## 1. Environment dan fixture

Gunakan local Supabase disposable atau staging terpisah yang diotorisasi, bukan production. Cocokkan project ref di dashboard, konfigurasi web dan mobile, serta migration list. Siapkan kelompok A dan B, Murabbi A/B aktif, operator aktif, anggota A1/A2/A3 aktif, B1 aktif, anggota aktif tanpa grup, akun pending/nonaktif, A2 penguji awal, serta satu penguji yang dicabut kewenangannya. Siapkan canonical juz mapping dan ayat contoh surah 112:1–4 serta split-surah yang telah divalidasi. Gunakan ID sintetis. Simpan password/token di kanal lokal privat; jangan commit fixture kredensial. Reset hanya local disposable yang sudah dipastikan, tidak remote.

## 2. Baseline dan perintah

```powershell
# root (sesuaikan toolchain aktual, cek lockfile terlebih dahulu)
 git status --short
 git rev-parse HEAD
 npm ci
 npm run build
# mobile
 Push-Location mobile
 flutter --version
 flutter pub get
 dart format --output=none --set-exit-if-changed lib test
 flutter analyze
 flutter test
 Pop-Location
```

Gunakan FVM bila checkout mengharuskannya. `dart format` check di atas tidak menulis file; bila repo existing belum format, catat baseline dan format hanya file scope. `npm ci`/`flutter pub get` tidak dijalankan terhadap checkout user tanpa mempertimbangkan perubahan lokal. Untuk local Supabase cek CLI help, `supabase start`, `supabase migration list --local`, dan clean replay pada instance disposable yang tepat; bila repo seed berisi data nyata, gunakan konfigurasi/fixture sanitized, jangan replay seed asli. Untuk staging ikuti `docs-mobile/STAGING-HANDOFF.md`; tidak menggunakan service key untuk negative tests.

Script existing yang terlihat di `mobile/tool/`: `qr_roundtrip.mjs`, `replay_contract.mjs`, `replay_study.mjs`, `replay_asa.mjs`, `smoke_web_fixture.mjs`, `smoke_operations_web.mjs`, `smoke_staging_report.mjs`, `verify_operations_edge.mjs`. Baca source dan argumen/env masing-masing sebelum menjalankan, bedakan fixture offline vs mutasi remote. Jangan menjalankan provisioning/seeding peserta asli. Test existing mobile meliputi attendance, auth, operations, study, ASA, reports dan widget. Tambah `tahfidz_fixture.json`, `replay_tahfidz.mjs` (atau harness yang mengikuti existing), tests per feature. Web tidak terlihat memiliki script test khusus di package.json, gunakan harness/fixture existing dan smoke browser, jangan mengaku automated test web tersedia jika belum dibuat.

## 3. Regresi existing wajib

| ID | Skenario | Expected |
|---|---|---|
| E01 | Login NIM/email, refresh/logout web dan Flutter | Shell sesuai role, token valid, tidak bocor setelah logout. |
| E02 | Pending, nonaktif, direct URL lintas role | Redirect/deny sesuai baseline. |
| E03 | Registrasi/approval, email change sesuai flags | Existing behavior tidak berubah; synthetic user. |
| E04 | QR anggota persisten, scan oleh murabbi | Kehadiran benar, QR lama tetap valid sesuai kontrak. |
| E05 | Dua scan bersamaan, grup salah, sesi ditutup | Satu entri sah, invalid ditolak. |
| E06 | Buka/tutup sesi liqa, history, izin/alpa | Tidak ada perubahan akibat setoran Tahfidz. |
| E07 | Pindah anggota, riwayat sendiri | Histori attendance tetap terlihat oleh peserta. |
| E08 | Tambah/ganti Murabbi, hapus grup kosong | RPC atomik dan scope tetap benar; tidak terblokir FK Tahfidz. |
| E09 | Hapus akun sesuai jalur existing | Tidak gagal akibat FK; privacy cleanup Tahfidz sesuai kontrak. |
| E10 | Amalan log, berhalangan, monitor | Nilai dan permission existing tetap. |
| E11 | ASA 2 overload, nilai lama, periode | Tidak ada perubahan skor/rubrik/proyeksi atau hak baca. |
| E12 | Quran daftar, surah, audio, tafsir, bookmark | Existing path, scroll, playback dan bookmark tetap. |
| E13 | Catatan pribadi CRUD | Tidak ada akses tambahan bagi peer/staff. |
| E14 | Export PDF/XLSX existing | Data dan scope sama, file dapat dibuka. |
| E15 | PWA reload/deep link/cache, mobile back/resume | Tidak ada crash/loop atau state stale. |
| E16 | Old client + new additive backend (flag off/on) | Existing feature tetap tanpa RPC baru. |
| E17 | New client + old backend atau missing RPC | Tahfidz unavailable, app existing tetap dapat dipakai. |
| E18 | Baseline RLS/grants/function signatures | Tidak melonggarkan akses existing, tidak ada regression 83-check yang relevan. |

## 4. Tahfidz functional matrix

| ID | Skenario | Expected |
|---|---|---|
| F01 | Pilih juz 1, 2 dan 30; konfirmasi | Union ayat valid, milestone sesuai batas juz; counts server. |
| F02 | Juz invalid, duplicate, kosong | Invalid ditolak; duplicate dinormalisasi atau ditolak konsisten. |
| F03 | Double submit target, concurrent create | Idempotent, hanya satu target aktif. |
| F04 | Replace/archive target | Target lama preserved; progress verified yang relevan tetap. |
| F05 | Practice mark/hide/audio/bookmark | Practice tidak menambah verification; Quran bookmark unchanged. |
| F06 | Sesi dari ayat di luar target, range terbalik | Ditolak; tidak ada sesi invalid. |
| F07 | Scan QR valid A1→A2 | Satu sesi paired, identitas minimum, tidak menulis attendance. |
| F08 | Input kode manual valid | Hasil sama seperti QR, token QR ikut consumed. |
| F09 | Kedua konfirmasi, start | Timestamp server, state in_progress; satu pihak saja tidak cukup. |
| F10 | Mode listening outcome campuran | Counts dari per ayat, skor ujian null, komentar tersimpan. |
| F11 | Review belum diterima | Tidak menambah progress; histori status reviewed. |
| F12 | Accept | Completed atomik, hasil muncul kedua akun dan monitoring, timestamp/durasi benar. |
| F13 | Dispute, revisi, accept | Review versi baru, history audit utuh, hasil final benar. |
| F14 | Exam 85/90/80, 1 dari 2 ayat passed | Nilai 85 dengan bobot sama; default coverage 50% gagal; 1 ayat verified. |
| F15 | Ubah rubric setelah sesi dibuat | Hasil menggunakan snapshot versi awal; histori tetap. |
| F16 | Setoran overlap 1–10 dan 6–15 | Total unik 15, volume tested 20. |
| F17 | Muraja'ah 1–15, 12 passed 3 retry | Unik tetap 15, volume kumulatif 35, tiga needs_revision. |
| F18 | Ayat not_tested | Tidak menambah volume/verified dan tidak menghapus status sebelumnya. |
| F19 | Void sesi final | Audit dan recompute; ayat dengan bukti lain tetap verified. |
| F20 | Cancellation/expiry | Tidak menambah progress, token tak berlaku. |
| F21 | History reciter vs listener, pagination/filter | ID sesi sama, statistik listener dan unique reciter benar, no duplicate on page. |
| F22 | Murabbi lihat anggota sendiri | Scoped target, activity, review, catatan; data grup lain tidak bocor. |
| F23 | Super Admin global, flag dan assignment | Authorized saja, configuration history tercatat. |
| F24 | Anggota pindah kelompok/Murabbi berganti | Histori pribadi tetap, akses lama dicabut, scope baru minimal. |
| F25 | Export dan timezone WIB | Tanggal/periode dan angka sama web/mobile, no token. |
| F26 | Quran API unavailable | Existing cache/fallback; progress/history/setoran backend independen dari API. |
| F27 | Kamera ditolak dan scanner background | Manual code fallback; camera release; tidak crash. |
| F28 | Timeout submit/accept, reconnect/retry | Same request id, exactly once finalization, fetch authoritative snapshot. |
| F29 | Akun dihapus saat paired/reviewed/completed | Nonfinal invalidated; final retention/redaction sesuai kontrak; existing delete tetap berhasil. |
| F30 | Backend kill switch flag off | No new writes; authorized history read-only; existing modules tetap. |
| F31 | Pilot group vs nonpilot | Capability benar dan direct RPC tidak bypass. |
| F32 | Web reciter + Flutter listener, lalu sebaliknya | Kontrak dan hasil identik termasuk review, dispute dan final. |

## 5. Security dan concurrency matrix

Uji lewat API dengan JWT akun berbeda, bukan service role. Catat HTTP/SQLSTATE/error code dan verifikasi tidak ada state mutation; RLS SELECT dapat mengembalikan 0 rows, bukan selalu HTTP 403.

| ID | Percobaan | Expected |
|---|---|---|
| S01 | Anon/pending/nonaktif atau stale JWT | Tidak dapat membaca/mutasi resource privat. |
| S02 | User A1 baca target A2 tanpa scope | Nol baris/forbidden, tidak bocor nama/komentar. |
| S03 | Direct insert/update/delete session/assessment/progress | Denied oleh grants/RLS. |
| S04 | Self-pair, claim peer di grup B atau tanpa grup | Denied tanpa perubahan. |
| S05 | QR absensi ke Tahfidz dan QR Tahfidz ke absensi | Invalid, tidak ada cross-module mutation. |
| S06 | Token expired, revoked, replay dan duplicate manual code | Invalid; raw token/hash tidak terbaca. |
| S07 | Dua claimant valid paralel (barrier) | Satu menang, yang lain conflict; exactly one listener. |
| S08 | Bruteforce kode manual sintetis | Rate limit persisted termasuk invalid attempts, generic error. |
| S09 | Client spoof role/id, totals, timestamps | Actor dari JWT, count/clock server; reject unexpected. |
| S10 | Review oleh reciter/pihak ketiga | Forbidden; listener only. |
| S11 | Exam tanpa assignment, revoke ketika in_progress | Submit ditolak; authorized cancellation/dispute path. |
| S12 | Missing/duplicate/out-of-range outcome, 101 atau -1 | Invalid assessment, state unchanged. |
| S13 | Stale revision, concurrent accept/void | Satu transition sah, conflict safe, no double progress. |
| S14 | Same idempotency key different payload | Conflict, no new mutation. |
| S15 | Monitoring akses group B via parameter, old mentor | Denied, scope live, peer identity minimal. |
| S16 | Malicious HTML/long comment, export formula injection | Escaped UI, size limit, spreadsheet treats text safely. |
| S17 | `SECURITY DEFINER` EXECUTE grants, search_path, missing actor | Explicit check, no PUBLIC/anon execute, schema-qualified. |
| S18 | Raw audit/token/profile phone/email/NIM lookup | No leak; only allowed projections. |
| S19 | Backend flags off via direct RPC | Denied independent of frontend. |
| S20 | Realtime unauthorized subscription or logout | No unauthorized event data; dispose channels. |
| S21 | Group/account deletion concurrent with claim | No orphan active session, no auth bypass, no regression in lifecycle. |

## 6. Parity dan performance

Fixture expected shared: canonical key, target denominator, unique verified, last tested status, selected/tested/passed counts, duration, score, version, status, scope. Replay through both SDKs and compare JSON normalized (ISO UTC, date only, numeric precision). Use synthetic 100/1,000/10,000 sessions and verify query plan/indexes, pagination and lack of N+1; measure p50/p95 and compare baseline, not absolute promises. Test network latency, slow API, retry and offline. Use Android/iPhone physical devices for camera/audio, permission, lock/resume, low memory, back navigation; record OS/build and actual result. If not available, explicitly skipped. Do not claim physical verification from emulator only.

## 7. Graphify evidence dan format laporan

Before/after test suite, graph updated on sanitized scope (SYSTEM-AUDIT). Query Tahfidz writes vs existing tables, route guards, reader, group deletion. Inspect graph changes and source diff. Graph evidence complements, never replaces tests.

```text
Test ID / revision / build / environment:
Fixture synthetic IDs (redacted):
Command or manual reproduction:
Expected / actual:
PASS | FAIL | SKIPPED (reason):
Evidence path (redacted):
Regression vs baseline / fix reference:
Graphify version / scope / query / update status:
```
