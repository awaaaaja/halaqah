# RELEASE & ROLLBACK | Halaqah Tahfidz

Rencana rilis brownfield yang menjaga existing web dan Flutter. Tidak ada instruksi di dokumen ini yang memberi izin otomatis untuk deployment production. Gunakan release owner dan otorisasi yang berlaku. Referensi existing: `docs-mobile/STAGING-HANDOFF.md`, `docs-mobile/RELEASE-RUNBOOK.md`, `mobile/.fvmrc`, migration list aktual, konfigurasi flavor.

## 1. Branch dan baseline

Periksa checkout lokal dan amankan perubahan user. Buat branch fitur dari baseline yang benar jika disetujui, bukan mengerjakan langsung `main`. Jangan force push/reset perubahan yang belum commit.

```powershell
 git status --short
 git rev-parse HEAD
 git fetch origin
 # jika working tree aman dan user mengizinkan branch baru
 git switch -c feature/tahfidz origin/main
```

Commit logis per slice: foundation, target, pairing, assessments, progress, web, Flutter, monitor, tests. Rebase/merge main sesuai praktik repo; bila upstream berubah, ulangi Graphify dan test kontrak yang terdampak. Graphify output lokal ignored; sanitasi scope dan update graph sebelum rilis, catat versi, commit, waktu, query dependency dan hasil source verification.

## 2. Rilis kompatibel bertahap

| Fase | Backend | Web | Mobile | Flag |
|---|---|---|---|---|
| Baseline | Existing | Existing | Existing | Tidak ada |
| Foundation | Additive migration | Existing | Existing | Off |
| Candidate | RPC v1 lengkap | New | Existing/new | Off |
| Staging pilot | RPC v1 | New staging | New staging | Pilot group |
| Production pilot (authorized) | RPC v1 | New compatible | New compatible | Pilot group |
| Expansion | Same/forward patch | New | Gradual rollout | Bertahap |

Old client wajib tetap bisa memakai absensi, amalan, ASA dan reader saat backend baru. New client bila RPC v1 tidak tersedia harus menyembunyikan Tahfidz dengan pesan unavailable, bukan crash atau retry tanpa batas. Jangan menghapus RPC/kolom lama. Deploy schema dulu, clients kemudian, enable flags terakhir. Feature capability server authoritative; build flag default off dapat menjadi tambahan. PWA cache/private data diuji; web redeploy versi terakhir yang stabil bisa dilakukan tanpa downgrade schema. Mobile distribusi memerlukan build number baru, bukan mengandalkan downgrade perangkat.

## 3. Pre-deploy checklist

- HEAD/release artifact, migration diff, graph update, scope dan test matrix diperiksa; catat blocker dan bukti. Pastikan 23 baseline migrations (atau jumlah HEAD aktual) dan migration history remote cocok; audit drift sebelum push.
- Konfirmasi project ref, endpoint, flavor, key type (publishable only in client), Auth callbacks, signing config, environment dan akses release. Jangan menyimpan secrets di repo atau logs.
- Pastikan backup/recovery sesuai layanan Supabase yang tersedia, uji restore pada environment terpisah jika didukung, catat recovery point dan pihak yang berwenang. Tidak menjanjikan PITR jika plan tidak mendukungnya.
- Uji clean replay dan upgrade dari schema existing, old clients, grants/RLS, concurrent pairing, deletion lifecycle, flag off, authorized history; pastikan tidak ada PII dalam fixture/export/log/Graphify.
- Siapkan rollback artifact web, mobile stable build/reference, migration forward-fix plan, on-call owner dan daftar pilot group sintetis untuk staging.

Contoh CLI dari runbook existing, selalu periksa `supabase --help`, `supabase db push --help` dan project ref sebelum menjalankan. Jangan menganggap seluruh CLI versi mendukung flag yang sama.

```powershell
$stagingRef = Read-Host 'Project Ref staging yang sudah diverifikasi'
if ([string]::IsNullOrWhiteSpace($stagingRef)) { throw 'Project Ref wajib diisi' }
supabase migration list "--remote=$stagingRef"
supabase db push "--remote=$stagingRef" --dry-run
# Hanya jika staging benar, dry-run sesuai dan pemilik mengizinkan:
# supabase db push "--remote=$stagingRef"
# supabase migration list "--remote=$stagingRef"
```

Untuk CLI lama gunakan mekanisme `--linked` sesuai docs-mobile dan pastikan project benar. Jangan `db reset` remote. Jangan push jika history/drift belum dipahami. Production tidak boleh diakses memakai script staging hanya dengan mengganti ref sembarang.

## 4. Build dan distribusi

Web: `npm run build`, verifikasi env staging, route refresh/deep links, cache PWA, test dengan akun sintetis, deploy preview yang terpisah. Jangan mengganti config Vercel production tanpa approval.

Flutter: gunakan toolchain/flavor checkout. Contoh mengikuti runbook existing:

```powershell
# dari mobile/, konfigurasi staging.local yang tidak di-commit
flutter analyze
flutter test
flutter build apk --release --flavor staging --split-per-abi --target-platform android-arm64 --dart-define-from-file=staging.local
```

Perintah staging di atas memerlukan signing/config yang sudah sah. Untuk authorized production: appbundle `flutter build appbundle --release --flavor prod --dart-define-from-file=prod.local`; iOS `flutter build ipa --release --flavor prod --dart-define-from-file=prod.local` pada macOS/Xcode dengan signing yang benar. Build tidak otomatis mengunggah. Verifikasi version/build number, signature, callback, environment, physical devices. Gunakan internal testing/TestFlight dan gradual distribution sesuai runbook; jangan klaim berhasil tanpa bukti.

## 5. Pilot dan observability

Aktifkan capability untuk kelompok pilot yang disetujui, mulai target/latihan, lalu pairing, lalu exam setelah assignment/rubrik benar. Cross-group tetap off dalam v1. Server enforce semua flags. Sediakan history read-only ketika disabled. Normal disable: hentikan sesi baru, izinkan penyelesaian in-flight hanya jika kebijakan drain eksplisit dan aman; emergency kill: tolak seluruh mutation feature selain authorized cancel/void/config, hentikan QR baru, revoke live tokens; pertahankan data dan status untuk recovery. Dokumentasikan treatment in-flight, jangan auto-complete.

Monitor agregat tanpa token/PII: error/timeout RPC, pairing success vs failure, conflict/replay, finalization duplicate (harus nol), scope denial, dashboard p95, app crash, existing login/attendance/ASA/worship/report behavior. Baseline metric sebelum pilot; catat periode dan denominator. Hentikan ekspansi jika ada data corruption, unauthorized access, regression existing, atau finalization inconsistency. Threshold latency dan jumlah crash disesuaikan baseline dan release owner, bukan angka arbitrer. Cek staging dengan fixture sebelum membuka cohort lain.

## 6. Playbook rollback

| Gejala | Tindakan awal | Pemulihan |
|---|---|---|
| UI Tahfidz rusak, backend aman | Flag off, history read-only | Redeploy web stable; siapkan mobile build kompatibel baru. |
| QR collision/replay/rate limit gagal | Disable pairing + revoke live tokens | Patch RPC/constraints additive, replay concurrency tests, reissue token sah. |
| Nilai/progress salah | Disable review/finalize; freeze evidence | Audit affected sessions, repair projection dari evidence valid, correction audited; jangan edit score massal tanpa review. |
| Unauthorized read/write atau PII leak | Emergency off; restrict affected grants/RPC via reviewed forward fix | Investigate access logs redacted, revoke secrets if needed, incident handling, retest RLS. |
| Existing login/attendance/ASA regression | Stop rollout; restore compatible frontend if applicable | Trace graph+source and migration effects; forward patch only affected contract, full regression. |
| Migration gagal/drift | Stop push; inspect remote history and transaction outcome | Repair with new reviewed migration; no rerun blind or delete history. |
| App mobile crash | Disable feature backend, halt distribution | Release higher build number with fix/compatible code; old installed clients protected by server flag. |
| External Quran API outage | Reader fallback/cache; show unavailable | Keep progress/history available; no modification to existing content semantics. |

### Order of recovery

1. Identify environment and incident severity, record timestamps/commit/flags; disable affected feature server-side if authorized. Preserve existing modules and evidence.
2. Stop new mutations, assess pending sessions and preserve review drafts/history. No auto-confirm. In emergency, authorized cancellation/void is audited.
3. Compare DB catalog/migration history, logs and source; run targeted Graphify queries in sanitized workspace. Do not expose tokens/PII.
4. Roll back web artifact only if compatible; for backend prefer forward-fix SQL migration with data preservation. No destructive down migration or production `DROP TABLE` to undo feature. Do not delete Tahfidz records simply because flag is off.
5. Restore database backup only as last resort with explicit owner authorization, recovery plan and impact assessment of all modules since recovery point. Prefer restore into isolated environment and selective validated repair; do not overwrite newer valid production transactions blindly.
6. Re-run relevant regressions plus critical E01–E18, security and parity checks; graph update after fix. Re-enable pilot only with owner approval and proof.

## 7. Evidence and handoff

Record release revision, Graphify version/scope/update, migration IDs and environment, web URL/build, mobile version/build and signing verification (no secrets), config flags/pilot scope, test report, known issues/skipped tests, rollback artifact reference, owner and recovery instructions. Report what was actually executed vs pending. Keep docs updated when wire contracts or lifecycle change. Do not commit local graph output; `.gitignore` existing remains. Full production rollout is separate from preparation of release candidate.
