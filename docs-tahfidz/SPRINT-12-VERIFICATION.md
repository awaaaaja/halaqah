# Sprint 12 Tahfidz | Regresi dan security testing

**2 Desember 2026 WIB.** Baseline `main` di `42bedb4`. Sprint 12 tidak menambah fitur produk. Scope: menjalankan matriks regresi/security yang tersedia, menambah replay regresi khusus, mengaudit katalog fungsi/grant/RLS, menguji namespace QR, penghapusan akun/grup, fallback klien lama, PWA, dan performa indikatif. [Matriks uji](REGRESSION-TEST.md) · [Kontrak database](DATABASE-CONTRACT.md) · [Sprint 11](SPRINT-11-VERIFICATION.md)

## Sprint / HEAD awal dan akhir

- Awal dan akhir: `main` @ `42bedb4`; seluruh perubahan Sprint 08-12 masih ada di working tree sesi paralel dan **belum di-commit**.
- Tidak ada perubahan commit, branch, flag staging, data remote, atau deployment. Tidak ada migrasi yang diterapkan ke staging pada sprint ini.
- Feature Tahfidz tetap **nonaktif** sampai release owner menyetujui. Dokumen ini tidak mengklaim staging, perangkat fisik, atau concurrency barrier yang tidak dapat dijalankan.

## Graphify: versi, scope aman, before/after, query/edge, status

- Versi **0.9.32**, mode code-only, sanitized scope. Sebelum: **3.624 simpul / 4.533 edge / 256 komunitas / 324 manifest** (snapshot Sprint 11). Sesudah `graphify update .`: **3.641 simpul / 4.558 edge / 251 komunitas / 327 manifest** dan 286 file corpus.
- Query `Tahfidz session deletion, participant erasure and group deletion ... RLS, audit and RPC` menemukan 296 node, termasuk `tahfidz_models.dart`, `tahfidz_repository.dart`, `TahfidzSessionView.vue`, `00007_fix_p1_rls.sql`, dan `Lifecycle deletion compatibility`.
- Query `Tahfidz client calls ... monitor, report, history routes and regression replay tests` (context `call`) menemukan edge `replayTahfidzRegression() --calls--> pairingFixture()` dan seluruh runner `replayTahfidzPairing`, `replayTahfidzReview`, `replayTahfidzExam`, `replayTahfidzHistory`, `replayTahfidzStaff`, `replayTahfidzClients` di komunitas `replay_contract.mjs`.
- Sanitasi manifest bersih: tidak ada `ACCOUNTS.md`, `LAPORAN_DATA_ANGGOTA`, `Kredensial`, backup, provisioning, seed, `KELOMPOK_ASA`/`MENTOR_ASA`, `.env`, `graphify-out`, `dist`, atau `.dart_tool`. Snapshot: `graphify-out/2026-12-02-sprint-12-verified/`.
- Status: **selesai untuk code graph**. Label semantik LLM tetap tidak tersedia karena tidak ada API key; edge pemanggilan fungsi SQL dan alias `@/` tidak dipancarkan extractor dan diverifikasi dari source/replay.

## Environment dan batas eksekusi

| Environment | Status | Dampak |
|---|---|---|
| PGlite + 33 migrasi asli | Tersedia | Replay kontrak, regresi, security, dan performa indikatif. |
| Clean Supabase local (`supabase start`) | **Tidak tersedia** | Docker tidak terpasang; `migration list --local` dan Data API/PostgREST nyata tidak dijalankan. |
| Staging terpisah | **Tidak tersedia** | Tidak ada kredensial/window yang disetujui; upgrade, RLS remote, dan 83-check baseline tidak diulang. |
| Android/iPhone fisik | **Tidak tersedia** | `flutter devices` hanya Windows desktop; kamera, audio, permission, lock/resume tidak diuji di perangkat. |
| Concurrency barrier nyata | **Tidak tersedia** | Paket `embedded-postgres` tidak ada; suite `replay_tahfidz_pairing_concurrency.mjs` tidak dapat dijalankan. |
| Playwright Chromium + fixture Supabase | Tersedia | Smoke web 360×800, termasuk PWA, outage, dan backend lama. |
| Graphify + API key LLM | Code-only | Tidak ada label semantik tambahan. |

## Implementasi dan file yang berubah

**Backend**

- `supabase/migrations/20261202180000_harden_baseline_definer_search_path.sql` — baru. `CREATE OR REPLACE` untuk `public.get_current_user_role()` dan `public.handle_new_user()` dengan `SET search_path = ''`; trigger signup mempertahankan seluruh kolom registrasi baseline (nama, nim, prodi, kelas, angkatan, no_hp, email) dan `REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated`.
- Tidak ada tabel, policy, signature RPC Tahfidz, atau grant baru yang mengubah kontrak klien.

**Verifikasi**

- `mobile/tool/replay_tahfidz_regression.mjs` — baru. Audit katalog (`search_path`, anon/table grants, versi RPC, actor dari `auth.uid()`), fake JWT/claim escalation, namespace QR absensi vs Tahfidz, erasure akun penyetor, penghapusan grup, scope laporan, indeks, dan pengukuran monitor 100/1.000/10.000 sesi.
- `mobile/tool/replay_contract.mjs` — memanggil suite regresi setelah suite staf, menegakkan 23 migrasi baseline + 10 aditif, dan tetap mendukung `--clients`.
- Smoke browser Sprint 12 (`%TEMP%/opencode/sprint12-resilience-smoke.mjs`, tidak di-commit) — menjalankan ulang alur staf Sprint 11 sebagai regresi, lalu menambah PWA cache, outage API, dan backend lama.

## Kontrak database/wire yang berubah

- Tidak ada perubahan wire contract untuk web/Flutter. `get_current_user_role()` dan `handle_new_user()` mempertahankan return/behavior; hanya `search_path` dan grant trigger yang diperketat.
- `get_current_user_role()` tetap dapat dieksekusi `anon` seperti baseline karena dipakai policy RLS; untuk anon fungsi hanya mengembalikan `NULL` (tidak ada `auth.uid()`), sehingga tidak membuka data. Ini dicatat sebagai residual, bukan perubahan perilaku.
- `tahfidz_report_v1` tetap membatasi 1.000 baris dan mengembalikan `REPORT_FILTER_REQUIRED` di atas batas. Batas inklusif 1.000 baris diverifikasi.
- Tidak ada perubahan pada `tahfidz_monitor_v1`, `tahfidz_analytics_v1`, pairing, review, ujian, histori, ASA, absensi, catatan, atau bookmark.

## Hasil matriks regresi dan security

Legenda: **PASS** dijalankan dan lulus; **SKIPPED** tidak dapat dijalankan karena environment; tidak ada status **FAIL** yang tersisa.

| ID | Cakupan aktual | Status | Bukti |
|---|---|---|---|
| E01 | Login NIM/email, guard guest, logout/redirect role (smoke baseline); widget auth Flutter | PASS | EV-06, EV-04 |
| E02 | Pending, approval, direct URL lintas role, anggota dialihkan sebelum RPC monitor | PASS | EV-06, EV-05 |
| E03 | Registrasi + konfirmasi email/pending; replay lookup NIM dan approval | PASS | EV-06, EV-01 |
| E04 | QR anggota/scan, check-in unik | PASS (replay); roundtrip PNG **SKIPPED** | EV-01, EV-08 |
| E05 | Dua check-in/sesi, grup salah, sesi ditutup | PASS | EV-01 |
| E06 | Buka/tutup sesi liqa, histori, izin/alpa | PASS | EV-01 |
| E07 | Riwayat attendance tetap terlihat setelah pindah grup | PASS | EV-01 |
| E08 | Ganti Murabbi dan hapus grup aman | PASS | EV-01, EV-02 |
| E09 | Hapus akun; erasure Tahfidz; hapus grup berisi pilot/note | PASS untuk fixture sintetis; FK baseline NO ACTION tetap risiko | EV-02 |
| E10 | Catatan/amalan/bookmark RLS | PASS | EV-07 |
| E11 | ASA formula, aktivasi, reassignment, Posttest | PASS | EV-01 |
| E12 | Batas Quran web + baris laporan; reader Flutter | PASS (bukan audio perangkat) | EV-07, EV-04 |
| E13 | Catatan pribadi tanpa akses staf/peer | PASS | EV-07 |
| E14 | XLSX terunduh dan scope laporan; PDF hanya jalur kode | PASS (XLSX); PDF **SKIPPED** | EV-05 |
| E15 | PWA service worker, cache, reload/deep link web | PASS (web); mobile fisik **SKIPPED** | EV-05 |
| E16 | Klien lama + backend aditif (upgrade/pilot cleanup) | PASS | EV-01 |
| E17 | Klien baru + RPC Tahfidz hilang | PASS | EV-05 |
| E18 | Katalog RLS/grant/signature | PASS dengan residual `get_current_user_role` anon | EV-02 |
| F01-F06 | Target juz, invalid/duplikat, replace/archive, practice, range sesi | PASS | EV-01 |
| F07-F13 | Pairing QR/manual, dua konfirmasi, review campuran, accept/dispute/revisi | PASS | EV-01 |
| F14-F19 | Ujian, snapshot rubrik, overlap, not_tested, void | PASS | EV-01 |
| F20-F25 | Expiry/cancel, histori/pagination, scope Murabbi, global, pindah grup, WIB | PASS | EV-01, EV-02 |
| F26 | Quran API unavailable | PASS untuk batas data/report; tidak ada uji jaringan nyata | EV-07 |
| F27 | Kamera ditolak/background | **SKIPPED** — tidak ada perangkat | — |
| F28 | Retry idempotensi/timeout | PASS di replay (idempotency); jaringan nyata **SKIPPED** | EV-01 |
| F29 | Akun dihapus saat sesi completed | PASS | EV-02 |
| F30 | Kill switch flag off | PASS | EV-02 |
| F31 | Pilot vs nonpilot | PASS | EV-01 |
| F32 | Web reciter + Flutter listener | PASS untuk parity fixture/replay klien; device **SKIPPED** | EV-01, EV-03 |
| S01 | Anon/pending/nonaktif/stale JWT | PASS | EV-02 |
| S02 | Baca target anggota lain | PASS | EV-01 |
| S03 | Direct insert/update/delete tabel Tahfidz | PASS | EV-02 |
| S04 | Self-pair/klaim peer grup lain | PASS | EV-01 |
| S05 | QR absensi ↔ Tahfidz | PASS | EV-02 |
| S06 | Token expired/revoked/replay/kode manual | PASS | EV-01 |
| S07 | Dua claimant paralel (barrier) | **SKIPPED** — `embedded-postgres` tidak ada | — |
| S08 | Bruteforce kode manual | PASS | EV-01 |
| S09 | Spoof role/claim JWT | PASS | EV-02 |
| S10 | Review oleh reciter/pihak ketiga | PASS | EV-01 |
| S11 | Exam tanpa assignment/revoke | PASS | EV-01 |
| S12 | Outcome hilang/duplikat/out-of-range | PASS | EV-01 |
| S13 | Stale revision/accept/void | PASS (sekuensial) | EV-01 |
| S14 | Idempotency key beda payload | PASS | EV-01 |
| S15 | Monitor grup lain/mentor lama | PASS | EV-02 |
| S16 | Komentar panjang/HTML/formula injection | PASS untuk batas panjang dan proyeksi; formula XLSX tidak diuji dengan file nyata | EV-01, EV-05 |
| S17 | `SECURITY DEFINER`, `search_path`, grant | PASS untuk seluruh 42 definer dan 59 fungsi Tahfidz | EV-02 |
| S18 | Raw token/profil/audit/PII | PASS untuk proyeksi RPC; PII repo tetap risiko | EV-02 |
| S19 | Flag off via RPC langsung | PASS | EV-02 |
| S20 | Realtime unauthorized/logout | **SKIPPED** — tidak ada stack Realtime nyata; modul Tahfidz tidak memakai channel realtime | — |
| S21 | Hapus grup/akun bersamaan dengan claim | PASS untuk lifecycle sekuensial; barrier **SKIPPED** | EV-02 |

## Tes dijalankan (command, environment, hasil)

| Pemeriksaan | Command / environment | Hasil |
|---|---|---|
| Replay kontrak penuh | `node mobile/tool/replay_contract.mjs <pglite>` | **Lulus 33 migrasi** (23 baseline + 10 aditif), seluruh suite baseline dan Tahfidz, termasuk katalog/security/regresi. |
| Replay + parity klien | `node mobile/tool/replay_contract.mjs <pglite> --clients` | Dijalankan; suite klien dan regresi tetap lulus. |
| Katalog keamanan | Replay PGlite | **59 fungsi Tahfidz, 24 tabel RLS, 42 definer**; seluruhnya `search_path` terkunci; anon tidak dapat mengeksekusi RPC Tahfidz; tabel Tahfidz tidak dapat diakses langsung oleh anon/authenticated. |
| Fake JWT | Replay PGlite | Claim `role=super_admin` pada akun anggota tidak menaikkan hak; `auth.uid()` tetap subjek JWT. |
| Namespace QR | Replay PGlite | Token absensi 32-hex ditolak Tahfidz; payload `halaqah:tahfidz:v1:` tidak ditemukan lewat `get_profile_by_token`; token sekali pakai. |
| Erasure akun | Replay PGlite | Sesi completed menjadi `voided`, target/progres terhapus, audit `participant_erasure`, komentar dihapus, penyimak melihat `Akun dihapus` dan bukan bukti sah. |
| Hapus grup | Replay PGlite | Grup pilot + catatan + anggota terhapus/terlepas tanpa sisa baris Tahfidz. |
| Scope laporan | Replay PGlite | Grup lain tidak masuk laporan; batas 1.000 baris inklusif; >1.000 menolak tanpa filter. |
| Performa indikatif | PGlite/WASM | Monitor p50/p95: 100 sesi **12/27 ms**, 1.000 **214/304 ms**, 10.000 **27.937/28.265 ms**; laporan 100 baris **10/12 ms**; lookup selektif memakai **Index Scan**. |
| Build web | `npm run build` | **Lulus**, 3,80 detik. |
| Analisis Flutter | `flutter analyze --no-pub` | **Bersih**, 7,3 detik. |
| Suite Flutter | `flutter test` | **70 lulus, 5 dilewati**. |
| Smoke staf Sprint 11 (regresi) | Playwright Chromium headless 360×800, Supabase fixture | **4 rangkaian lulus**, 0 `pageerror`, overflow 0 px. |
| PWA | Playwright context `serviceWorkers: 'allow'` | SW aktif; shell/`sw.js` di-cache; **tidak ada URL API** di Cache Storage; source `sw.js` mem-bypass host Supabase. |
| Outage API | Playwright route abort | Pesan “Tidak ada koneksi internet”, shell tetap hidup, pemulihan setelah jaringan kembali. |
| Backend lama | Playwright RPC 404 `PGRST202` | Navigasi Tahfidz disembunyikan; halaman monitor/anggota menampilkan “Layanan Tahfidz belum tersedia di server”; tidak ada crash. |
| Smoke baseline auth | `node mobile/tool/smoke_web_fixture.mjs <playwright>` | **2 rangkaian lulus**: guard/login/pending/approval/cross-role dan signup. |
| Replay study | `node mobile/tool/replay_study.mjs <pglite>` | **Lulus** untuk notes, amalan, bookmark, dan stale revision. |
| Verifier operasi | `node mobile/tool/verify_operations_edge.mjs` | **Lulus** untuk otorisasi caller, detach, proyeksi minimal, create user, rollback. |
| Verifier reader/report | `node mobile/tool/verify_tahfidz_reader_report.mjs` | **Lulus** batas Quran web dan baris laporan bersama. |
| Paritas laporan | `node mobile/tool/verify_tahfidz_report_parity.mjs` | **Lulus**; field identitas/komentar/token dibuang, urutan WIB benar. |
| Roundtrip PNG QR | `node mobile/tool/qr_roundtrip.mjs <deps> <fixture.png>` | **SKIPPED** — `pngjs` dan fixture PNG ekspor tidak tersedia; tidak diklaim lulus. |

### Catatan performa

Angka 10.000 sesi sangat superlinear di PGlite/WASM (single-thread, tanpa parallel worker) dan **bukan** SLA produksi. Ambang suite (1 detik/5 detik/60 detik) adalah sanity guard agar replay tidak menggantung, bukan target produk. Penyebab utama: `tahfidz_monitor_v1` membangun JSONB dan metrik untuk seluruh sesi dalam scope sebelum pagination. Rekomendasi: ukur ulang pada Postgres nyata dengan data 10.000 baris; bila >1 detik, dorong predikat `p_after`/tanggal ke CTE `scoped_sessions` atau tambahkan filter tanggal default. Tidak ada optimasi yang diterapkan pada sprint ini agar tidak menambah risiko regresi tanpa baseline produksi.

## Bukti terformat

**EV-01 — Replay kontrak penuh**

```text
Test ID / revision / build / environment: EV-01 / 42bedb4 + working tree / PGlite 33 migrasi / Node 26.13.1
Fixture synthetic IDs (redacted): kelompok/anggota UUID sintetis, email *.example.invalid
Command or manual reproduction: node mobile/tool/replay_contract.mjs <pglite>
Expected / actual: seluruh suite baseline + Tahfidz lulus / 33 migrasi diterapkan, semua suite lulus
PASS | FAIL | SKIPPED (reason): PASS
Evidence path (redacted): %TEMP%/sprint12-replay.log
Regression vs baseline / fix reference: tidak ada regresi pada suite Sprint 08-11
Graphify version / scope / query / update status: 0.9.32 / code-only sanitized / update sesudah perubahan / selesai
```

**EV-02 — Katalog dan security regression**

```text
Test ID / revision / build / environment: EV-02 / working tree / PGlite / Node 26.13.1
Fixture synthetic IDs (redacted): akun QA sintetis; tidak ada data peserta
Command or manual reproduction: suite replay_tahfidz_regression.mjs via replay_contract
Expected / actual: 59 fungsi, 24 tabel, 42 definer terkunci; fake JWT/QR/deletion/scope ditolak atau dibersihkan sesuai kontrak / sesuai
PASS | FAIL | SKIPPED (reason): PASS
Evidence path (redacted): %TEMP%/sprint12-replay.log baris “Tahfidz regression …”
Regression vs baseline / fix reference: migrasi 20261202180000 menutup search_path definer baseline
Graphify version / scope / query / update status: 0.9.32 / snapshot sprint-12-verified
```

**EV-03 — Parity klien**

```text
Test ID / revision / build / environment: EV-03 / working tree / PGlite + --clients
Fixture synthetic IDs (redacted): fixture report bersama
Command or manual reproduction: node mobile/tool/replay_contract.mjs <pglite> --clients
Expected / actual: kontrak web/Flutter sama / suite klien lulus
PASS | FAIL | SKIPPED (reason): PASS
Evidence path (redacted): %TEMP%/sprint12-replay-clients.log
Regression vs baseline / fix reference: parity Sprint 11 tetap
Graphify version / scope / query / update status: 0.9.32 / code-only
```

**EV-04 — Build dan Flutter**

```text
Test ID / revision / build / environment: EV-04 / working tree / Vite 8.1.4, Flutter 3.50.1
Fixture synthetic IDs (redacted): widget fixture
Command or manual reproduction: npm run build; flutter analyze --no-pub; flutter test
Expected / actual: build sukses, analisis bersih, seluruh tes lulus / build 3,80 s, 70 lulus 5 dilewati
PASS | FAIL | SKIPPED (reason): PASS
Evidence path (redacted): terminal log sesi
Regression vs baseline / fix reference: tidak ada isu analyzer
Graphify version / scope / query / update status: 0.9.32
```

**EV-05 — Smoke web regresi + resilience**

```text
Test ID / revision / build / environment: EV-05 / working tree / Playwright Chromium headless 360×800
Fixture synthetic IDs (redacted): Supabase diintersepsi fixture sintetis
Command or manual reproduction: node %TEMP%/opencode/sprint12-resilience-smoke.mjs <playwright-core>
Expected / actual: 4 alur staf + PWA + outage + backend lama lulus, 0 pageerror / sesuai (8 PASS)
PASS | FAIL | SKIPPED (reason): PASS
Evidence path (redacted): console smoke; screenshot Sprint 10 tetap berlaku
Regression vs baseline / fix reference: alur Sprint 11 tidak berubah
Graphify version / scope / query / update status: 0.9.32
```

**EV-06 — Smoke baseline auth**

```text
Test ID / revision / build / environment: EV-06 / working tree / Playwright / Vite 5189
Fixture synthetic IDs (redacted): member/operator/registrant sintetis
Command or manual reproduction: node mobile/tool/smoke_web_fixture.mjs <playwright-core>
Expected / actual: guard, login, pending, approval, cross-role, signup lulus / 2 PASS
PASS | FAIL | SKIPPED (reason): PASS
Evidence path (redacted): terminal log sesi
Regression vs baseline / fix reference: baseline auth tidak berubah
Graphify version / scope / query / update status: 0.9.32
```

**EV-07 — Verifier dan replay study**

```text
Test ID / revision / build / environment: EV-07 / working tree / Node 26.13.1 + PGlite
Fixture synthetic IDs (redacted): asa_fixture, tahfidz_staff_fixture
Command or manual reproduction: verify_operations_edge.mjs; verify_tahfidz_reader_report.mjs; verify_tahfidz_report_parity.mjs; replay_study.mjs
Expected / actual: seluruh verifier lulus / lulus
PASS | FAIL | SKIPPED (reason): PASS
Evidence path (redacted): terminal log sesi
Regression vs baseline / fix reference: tidak ada perubahan proyeksi
Graphify version / scope / query / update status: 0.9.32
```

**EV-08 — Roundtrip PNG QR**

```text
Test ID / revision / build / environment: EV-08 / working tree / Node 26.13.1
Fixture synthetic IDs (redacted): tidak ada
Command or manual reproduction: node mobile/tool/qr_roundtrip.mjs <deps> <fixture.png>
Expected / actual: QR decode roundtrip / tidak dijalankan
PASS | FAIL | SKIPPED (reason): SKIPPED — pngjs dan fixture PNG ekspor tidak tersedia
Evidence path (redacted): —
Regression vs baseline / fix reference: —
Graphify version / scope / query / update status: 0.9.32
```

## Regresi existing dan security

- **Tidak ada FAIL yang tersisa** setelah suite regresi dijalankan. Dua kegagalan awal selama penulisan suite diperbaiki di harness (tipe parameter UUID, bentuk hasil `count`, dan posisi `SET ROLE`), bukan dengan melonggarkan kontrak.
- Katalog membuktikan 24 tabel `tahfidz_*` memiliki RLS aktif dan **nol** grant langsung ke `anon`/`authenticated`; 59 RPC Tahfidz hanya dieksekusi `authenticated`, seluruhnya berversi `_v1`, dan tidak menerima `p_actor`/`p_user_id` dari klien.
- Seluruh 42 fungsi `SECURITY DEFINER` publik memiliki `search_path` terkunci. Migrasi baru juga mencabut EXECUTE `handle_new_user()` dari `anon` dan `authenticated` sehingga trigger signup tidak dapat dipanggil sebagai RPC.
- Tidak ada penulisan attendance dari alur Tahfidz; namespace QR tetap terpisah; token mentah tidak dapat dibaca klien.
- Baseline auth, ASA, operasi grup, study/amalan, dan laporan tetap lulus. Tidak ada perubahan kontrak auth/attendance/ASA/notes/bookmark.

## Risiko, blocker, dan keputusan

1. **Staging belum diuji.** Migrasi 32-33, RLS/PostgREST remote, dan Data API baseline tidak diverifikasi di staging. Ini blocker rilis, bukan alasan untuk mengklaim lulus.
2. **Concurrency barrier belum diuji.** S07/S21 hanya sekuensial. Diperlukan instance Postgres nyata dan dua koneksi paralel untuk membuktikan exactly-one-winner.
3. **Perangkat fisik belum diuji.** Kamera, audio, permission, lock/resume, dan back navigation Android/iPhone semuanya SKIPPED; widget/lifecycle test tidak menggantikannya.
4. **Performa 10.000 sesi belum representatif.** Monitor membangun seluruh baris scope sebelum pagination; ukur ulang di Postgres sebelum rilis dan pertimbangkan push-down filter/pagination.
5. **FK baseline `NO ACTION`.** `attendances.user_id`, `notes.user_id`, `quran_bookmarks.user_id`, dan `penilaian_asa.user_id` dapat menggagalkan penghapusan akun yang sudah memiliki baris tersebut. Uji E09 memakai akun sintetis tanpa baris baseline, jadi tidak membuktikan jalur itu. Ini risiko baseline di luar scope Tahfidz; perlu keputusan owner sebelum mengklaim “hapus akun selalu berhasil”.
6. **`get_current_user_role()` masih anon-executable** seperti baseline. Fungsi hanya mengembalikan `NULL` tanpa JWT dan dibutuhkan policy RLS; tidak ada data yang bocor, tetapi grant ini tidak memenuhi S17 secara literal. Perubahan grant memerlukan uji staging agar tidak memutus policy anon.
7. **PII masih tracked di Git** (`ACCOUNTS.md`, laporan anggota, backup penilaian, CSV/XLSX provisioning, seed report). Belum dihapus/di-commit pada sprint ini; perlu keputusan owner dan rotasi bila relevan.
8. **PDF, roundtrip PNG QR, Realtime, dan audio** tidak dijalankan penuh; jangan menganggapnya PASS.
9. Flag Tahfidz tetap off. Tidak ada keputusan produk yang diubah.

## Saran langkah berikutnya

1. Review lalu commit Sprint 08-12 terpisah; jangan mencampur perubahan paralel (`docs-mobile/STAGING-HANDOFF.md`, `verify_operations_edge.mjs`, `.gitattributes`, arsip 7z, `docs-tahfidz.zip`).
2. Setelah persetujuan release owner, terapkan migrasi `20261202170000` dan `20261202180000` ke staging, lalu ulangi katalog grant/RLS, 83-check Data API, dan smoke dengan akun sintetis.
3. Jalankan barrier concurrency pada Postgres nyata (dua klien paralel) untuk S07/S21 dan ukur performa 10.000 sesi sebelum mengaktifkan fitur.
4. Uji kamera/audio/lock/resume pada Android dan iPhone fisik; ulangi roundtrip PNG QR dengan `pngjs` + fixture ekspor.
5. Putuskan remediasi PII repo dan FK `NO ACTION` baseline sebelum rilis produksi.
