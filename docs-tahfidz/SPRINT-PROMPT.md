# SPRINT PROMPT | Implementasi Tahfidz 00–13

Copy prompt global + satu sprint aktif ke coding agent (OpenCode/Codex). Kerjakan berurutan dengan hasil nyata; tidak ada gate administratif tambahan. Baca `AGENTS.md` root dan `docs-tahfidz/AGENTS.md`, docs-mobile sesuai scope, lalu source. Jangan menjalankan sprint berikutnya otomatis bila user hanya meminta sprint tertentu.

## Prompt global

> Kamu mengembangkan modul Tahfidz pada repository Halaqah existing Vue/Flutter/Supabase, bukan membuat ulang proyek. Baca dan update Graphify lokal sebelum perubahan, query dependency sprint, verifikasi hasil terhadap source, dan update graph setelah perubahan serta test. Ikuti sanitasi scope SYSTEM-AUDIT; jangan indeks data peserta/rahasia. Jika Graphify tidak tersedia, laporkan blocker dan trace manual; jangan mengklaim sukses. Ikuti PRD, DATABASE-CONTRACT, INTEGRATION-MAP, REGRESSION-TEST, RELEASE-ROLLBACK. Pertahankan tiga role, existing auth, absensi, ASA, amalan, reader dan catatan. Gunakan migration additive, RPC scoped, feature flag off, fixture sintetis dan backend authority. Adaptasi nama/pola file jika source menuntut; hindari refactor, dependency dan aturan tidak perlu. Jangan push/deploy/reset remote tanpa persetujuan. Setelah pekerjaan, laporkan file, test yang benar-benar dijalankan, hasil Graphify, perubahan kontrak dan risiko/blocker. Update dokumen yang terdampak.

## Sprint 00 | Baseline audit dan Graphify

**Tujuan:** menemukan dependency dan baseline yang benar tanpa mutasi aplikasi atau database produksi.

**Prompt:** Periksa git status/HEAD, branch, perubahan lokal, versi Graphify dan output `graphify-out`. Baca report dan query auth/role, profil/group, QR absensi, Quran, ASA/amalan, operasi akun/grup, PWA dan mobile DI/routing. Sanitasi scope lalu refresh Graphify (CLI `graphify update .` atau skill sesuai versi). Bandingkan source/migrasi dengan graph dan dokumen mobile. Petakan dependency, grants/RLS, account lifecycle dan deployment. Jalankan baseline web build, Flutter analyze/test, fixture dan replay lokal/staging yang aman; jangan run script seeding data nyata. Catat perbedaan HEAD dan hasil uji sebelumnya. Buat daftar integration points dan temuan; update dokumen audit. Jangan mulai coding feature sampai scope dan kontrak dipahami.

**Output/acceptance:** baseline HEAD + branch, graph evidence (versi/scope/query/waktu), file/simbol dan dependency map, baseline test report termasuk failure existing; no unapproved mutations.

## Sprint 01 | Foundation, Quran index, flags

**Prompt:** Buat migration baru setelah migrasi terakhir aktual. Tambah metadata kanonis Quran, config singleton off, pilot group dan capability RPC. Verifikasi referensi juz/ayat terhadap eQuran numbering; seed metadata saja, bukan data peserta. Buat RLS/grants deny by default dan SQL function aman dalam migration yang sama. Tambah capability fixture/DTO shared. Test anon/pending/nonaktif, allowed pilot group, flag off, validitas metadata 114/30 dan batas juz. Jalankan clean replay dan upgrade staging yang diotorisasi, tanpa mengubah existing migration.

**Output:** SQL foundation, fixture, versi dataset dan bukti validasi, Graphify delta dan test akses. Flag default off dan old client unaffected.

## Sprint 02 | Target dan milestone

**Prompt:** Implement target, target_juz, milestones, target_ayahs, practice positions, initial progress projection. RPC create/get/archive target dengan idempotency, explicit replace, lock actor, canonical range validation. Milestone dipecah per juz/surah. Pastikan satu target aktif dan histori tidak terhapus. Tambahkan pure tests dan fixture multi-juz, split-surah, invalid input, retry request, akun tanpa group dan scope target. Jangan membuat UI besar pada sprint ini.

**Output:** migration, RPC contracts, tests; target deterministic, no duplicate, no verified progress dari practice.

## Sprint 03 | Secure peer pairing

**Prompt:** Tambahkan session, session ayahs, ephemeral token, attempt limit dan request log. Implement create, issue/rotate, claim, confirm, start/cancel dengan actor derived from JWT, scope satu kelompok, active account, state validation, revision dan locks. QR format Tahfidz terpisah; token random hash, TTL, manual code rate limit; tidak menggunakan profile QR. Exam mode baru dapat dimulai setelah assignment/rubric tersedia; flag exam masih off. Uji simultaneous claims, expiry, replay, self-pair, wrong group, stale account, invalid QR namespace, duplicate confirmations, retries dan token reissue after lost response.

**Output:** SQL and tests, no attendance write, exactly one valid claimant, server timestamps, two confirmations required. Graph query memastikan scanner adapter dapat digunakan tanpa coupling attendance.

## Sprint 04 | Penyimakan dan sesi review

**Prompt:** Implement assessment/assessment_ayahs, immutable revision, listening review per ayat passed/retry/not_tested, comment, submit, accept/dispute/resubmit. Data satu sesi, dua perspektif. Listener hanya sesi sendiri, reciter hanya resolve. Server hitung counts dan duration. Finalisasi dan progress update atomik; gunakan projection awal dari sprint 02, perkuat recompute di sprint 06. Uji exact range, invalid/duplicate/missing ayah, spoofed actor/count, review oleh pihak lain, no progress sebelum acceptance, retry setelah timeout dan dispute.

**Output:** RPC review/listening, state transition test, evidence atomic completion. Jangan menulis ASA/worship.

## Sprint 05 | Ujian dan rubrik

**Prompt:** Tambahkan examiner assignments, rubrik immutable/versioned, konfigurasi default usulan (lihat PRD), staff assignment RPC dan mode exam. Validate current active assignment and group on claim/start/submit; no exam grant solely by client role. Tajwid, kefasihan, mad integer 0–100, coverage per ayat; server calculates score/kelulusan dengan rubric snapshot. Listening scores null. Uji revoked examiner, score boundaries, changed settings mid-session, sample exam, mode mismatches dan ikhtibar wajib exam. Jangan ubah ASA grading.

**Output:** versioned assessment contract, exam tests, assignment scoped, graph verifies independent grading.

## Sprint 06 | Progress dan history

**Prompt:** Lengkapi projection per ayat dengan first/last verified, last tested, needs_revision, recompute after void. Read models target progress, dashboard, history perspective reciter/listener, distinct peers and total tested volume. Final evidence only valid completed nonvoided. Support audit correction/replacement path, idempotent finalization dan paginated history. Uji overlapping ranges, repeated Muraja'ah, not_tested, old target/new target, deletion policy, cancellation and void with other valid evidence. Fixture same on Vue/Flutter.

**Output:** deterministic server metrics, query/index review, tests and contract JSON example; no double count.

## Sprint 07 | Web member UI vertical slice

**Prompt:** Tambah module Vue sesuai integration map: route lazy, role guard existing, access menu gated, dashboard, select juz, milestone, setoran, QR/code, scanner, session, review, hasil dan histori dua perspektif. Implement API adapter with DTO/error mapping and local state cleanup. Use existing components/theme and QR libraries. UI loading, empty, invalid/expired, camera permission, offline, conflict, refresh/resume. Web Quran context link sementara jika reader integration sprint 09. Uji build and browser smoke, direct URL guards, mobile layout. Reuse fixture; don't add global styling or change existing homepage.

**Output:** member workflow web from target to final, fixture or staging evidence, graph update and list of touched existing files.

## Sprint 08 | Flutter member UI vertical slice

**Prompt:** Tambah `features/tahfidz` with repository interface, Supabase adapter, models/controller/provider, pages and QR wrapper. Register DI and route allowlist minimally, respect role shell. Implement same journey and wire contract as web. Use existing mobile_scanner, qr_flutter, secure auth, Riverpod; handle lifecycle camera/app pause, network, deep links, back, retries. Tests with injected repository and shared fixture, dart format, flutter analyze/test/build as toolchain permits. Run cross-client pairing web reciter→Flutter listener and reverse with synthetic accounts.

**Output:** working member Flutter screens, parity and regression evidence; no change in existing role enum or auth.

## Sprint 09 | Integrasi Quran Reader

**Prompt:** Integrate memorization view with eQuran content already in web/mobile. Use canonical target range, repeat audio, hide/reveal, mark practice, select setoran, resume position separate from quran_bookmarks. Reuse QuranContent/cache in Flutter and composable/adapter web; avoid modifying private reader or duplicating provider unless justified. Handle external API failure while target/history remain usable. Test existing reader audio, tafsir, bookmark, scroll, cache and offline; test target crossing juz boundary. Dispose audio on exit/logout.

**Output:** reader integration on both clients without regression, Graphify before/after reader dependencies.

## Sprint 10 | Monitoring Murabbi

**Prompt:** Implement scoped monitor RPC, detail member/target/session, current group summary, notes, examiner management only within granted scope. Add existing admin entry and Flutter mentor pages. If Murabbi acts as listener/examiner expose scan/session UI reused from member with permission check, not as reciter. Support privacy-safe projection for peer identities beyond own scope. Test current group, other group, changed mentor, moved member, no group, inactive and direct RPC, existing group operations. Add report scope filters and pagination.

**Output:** monitor UI web/mobile and test matrix, no broadened profiles policy, graph verifies current group dependency.

## Sprint 11 | Super Admin, analytics dan laporan

**Prompt:** Implement global monitoring, group drilldown, feature flags/pilot, assignment and rubric settings, audit and authorized void, PDF/XLSX export through existing libraries/patterns. No automatic changes to scores ASA. Report counts consistent with dashboard and date timezone WIB; comments only where authorized. Update UI and backend access tests; verify no PII/token in export logs. In-app events/polling for pending review and dispute; push only if existing infrastructure supports it and explicit need.

**Output:** global screens, reports parity fixtures, flag tested backend-side, audit correction path and graph update.

## Sprint 12 | Regression dan security testing

**Prompt:** Run REGRESSION-TEST full matrix on clean local and approved staging upgrade. Verify 23 baseline migrations plus new ones, grants/RLS and function search_path, old client/new backend, concurrent requests, fake JWT actor fields, QR namespace, expired/reused token, unauthorized access, account/group deletion, PWA cache, app resume, API outage, report scope and query performance. Run existing automated tests and web build, mobile tool scripts with synthetic data; use physical Android/iPhone for camera/audio where available. Fix regressions in scope. Refresh graph and compare baseline dependencies; update docs with actual results.

**Output:** evidence IDs, actual pass/fail/skipped, remaining risks and remediation, no claim for unavailable environment. Feature stays disabled until release owner approves.

## Sprint 13 | Pilot rollout dan recovery

**Prompt:** Follow RELEASE-ROLLBACK. Verify environment and migration history, backups/recovery, graph current HEAD and scope. Prepare deployment of additive schema with flags off, compatible web/mobile, smoke existing. Enable pilot group in authorized staging/production only with owner approval, observe pairing completion/errors and existing regression signals, verify backend kill switch and history read-only. Test disabling while sessions in flight; rehearse forward-fix and previous client compatibility on staging. Record revision, migration list, versions, flags, cohorts, test evidence and recovery instructions. No autonomous production deployment or irreversible data changes.

**Output:** release candidate/handoff, measured pilot if authorized, rollback evidence, final graph snapshot locally updated. Leave unsupported or unapproved production actions as explicit pending items.

## Format laporan singkat setiap sprint

```text
Sprint / HEAD awal dan akhir:
Graphify: versi, scope aman, before/after, query/edge, status:
Implementasi & file yang berubah:
Kontrak database/wire yang berubah:
Tes dijalankan (command, environment, hasil):
Regresi existing / security:
Risiko, blocker, keputusan yang berubah:
Saran langkah berikutnya:
```
