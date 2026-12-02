# DATABASE CONTRACT | Tahfidz v1

Seluruh **33 migrasi** Tahfidz dan hardening baseline telah diterapkan di Supabase staging, dengan flag fitur **off** dan belum ada grup pilot aktif. Target, pairing, penyimakan, ujian, progres, histori, monitoring, laporan, analitik, serta hardening definer lulus replay lokal dan pemeriksaan katalog staging. Schema `public` dengan prefix `tahfidz_` mengikuti pola repo. Waktu server memakai `timestamptz`, UUID berupa string, ayat integer, dan field wire memakai snake_case. Web dan Flutter memakai SDK serta JWT existing. [Bukti Sprint 01](SPRINT-01-VERIFICATION.md) · [Bukti Sprint 02](SPRINT-02-VERIFICATION.md) · [Bukti Sprint 03](SPRINT-03-VERIFICATION.md) · [Bukti Sprint 04](SPRINT-04-VERIFICATION.md) · [Bukti Sprint 05](SPRINT-05-VERIFICATION.md) · [Handoff staging](SPRINT-06-VERIFICATION.md#handoff-supabase-staging)

## 1. Relasi dan tabel

```mermaid
erDiagram
  GROUPS ||--o| TAHFIDZ_PILOT_GROUPS : "group_id CASCADE"
  PROFILES o|--o{ TAHFIDZ_CONFIG : "updated_by SET NULL"
  PROFILES ||--o{ TAHFIDZ_TARGETS : owns
  TAHFIDZ_TARGETS ||--o{ TAHFIDZ_TARGET_JUZ : contains
  TAHFIDZ_TARGET_JUZ ||--o{ TAHFIDZ_MILESTONES : derives
  TAHFIDZ_QURAN_AYAH ||--o{ TAHFIDZ_TARGET_AYAHS : references
  TAHFIDZ_TARGETS ||--o{ TAHFIDZ_TARGET_AYAHS : contains
  TAHFIDZ_MILESTONES ||--o{ TAHFIDZ_TARGET_AYAHS : includes
  TAHFIDZ_TARGET_AYAHS ||--o{ TAHFIDZ_PRACTICE_POSITIONS : locates
  TAHFIDZ_TARGETS ||--o{ TAHFIDZ_TARGET_REQUESTS : records
  PROFILES ||--o{ TAHFIDZ_SESSIONS : reciter
  PROFILES o|--o{ TAHFIDZ_SESSIONS : listener
  TAHFIDZ_SESSIONS ||--o{ TAHFIDZ_PAIRING_TOKENS : issues
  TAHFIDZ_SESSIONS o|--o{ TAHFIDZ_REQUEST_LOG : records
  TAHFIDZ_SESSIONS ||--o{ TAHFIDZ_SESSION_AYAHS : selects
  TAHFIDZ_SESSIONS ||--o{ TAHFIDZ_ASSESSMENTS : versions
  TAHFIDZ_ASSESSMENTS ||--o{ TAHFIDZ_ASSESSMENT_AYAHS : evaluates
  TAHFIDZ_ASSESSMENTS ||--o| TAHFIDZ_ASSESSMENT_RESOLUTIONS : resolves
  TAHFIDZ_SESSION_AYAHS ||--o{ TAHFIDZ_ASSESSMENT_AYAHS : restricts
  TAHFIDZ_QURAN_AYAH ||--o{ TAHFIDZ_SESSION_AYAHS : identifies
  PROFILES ||--o{ TAHFIDZ_AYAH_PROGRESS : tracks
  TAHFIDZ_QURAN_AYAH ||--o{ TAHFIDZ_AYAH_PROGRESS : tracks
  TAHFIDZ_RUBRICS o|--o{ TAHFIDZ_SESSIONS : snapshots
  TAHFIDZ_RUBRICS ||--o| TAHFIDZ_CONFIG : active_reference
  PROFILES ||--o{ TAHFIDZ_EXAMINER_ASSIGNMENTS : authorizes
  GROUPS ||--o{ TAHFIDZ_EXAMINER_ASSIGNMENTS : scopes
  PROFILES ||--o{ TAHFIDZ_EXAM_ADMIN_REQUESTS : records
  PROFILES ||--o{ TAHFIDZ_MENTOR_NOTES : subject
  TAHFIDZ_SESSIONS o|--o{ TAHFIDZ_AUDIT_LOGS : records
  TAHFIDZ_SESSIONS o|--o| TAHFIDZ_SESSIONS : replacement
```

Relationship diagram logical; nullable references and retention rules below take priority. Use `NOT NULL` unless indicated `?`; default timestamps server `now()`. All named tables new; reference existing `profiles(id)` and `groups(id)` read-only. Proposed column specification:

| Table | Fields and constraints |
|---|---|
| `tahfidz_quran_ayah` | `surah_no smallint`, `ayah_no smallint`, `juz_no smallint`, `ordinal int UNIQUE`, `source_version text`; PK `(surah_no,ayah_no)`, checks 1–114, ayah > 0, juz 1–30; server-maintained immutable canonical dataset for supported numbering convention. |
| `tahfidz_config` | Singleton `id`, `enabled bool default false`, `pairing_enabled bool default false`, `exam_enabled bool default false`, `pilot_only bool default true`, `cross_group_enabled bool default false`, `mentor_exam_assignment_enabled bool default false`, `active_rubric_id uuid`, `updated_at`, `updated_by?`. Perubahan client hanya melalui RPC. |
| `tahfidz_pilot_groups` | `group_id uuid PK REFERENCES groups(id) ON DELETE CASCADE`, `enabled bool DEFAULT true`, `updated_at`; FK validates existence and removes the pilot entry when a group is deleted. |
| `tahfidz_targets` | `id uuid PK`, `user_id uuid`, `status active/archived`, `started_at`, `target_date date?`, `archived_at?`, `created_at`, `request_id uuid`; unique `(user_id,request_id)`, partial unique active per user. Completion derived not a mutable status. |
| `tahfidz_target_juz` | `target_id uuid`, `juz_no smallint`; PK pair, valid range, FK target CASCADE. |
| `tahfidz_milestones` | `id uuid PK`, `target_id`, `juz_no`, `surah_no`, `ayah_start`, `ayah_end`, `sequence int`, unique target/sequence and target/juz/surah; validate canonical range. |
| `tahfidz_target_ayahs` | `target_id`, `surah_no`, `ayah_no`, `milestone_id`; PK `(target_id,surah_no,ayah_no)`; FK canonical and target; composite FK to milestone within same target. |
| `tahfidz_sessions` | `id uuid PK`, `reciter_id uuid?`, `listener_id uuid?`, `reciter_group_snapshot uuid?`, `listener_group_snapshot uuid?`, `target_id uuid?`, `activity_type`, `assessment_mode`, `status`, `rubric_id uuid?`, `reciter_confirmed_at?`, `listener_confirmed_at?`, `created_at`, `paired_at?`, `started_at?`, `ended_at?`, `reviewed_at?`, `completed_at?`, `expires_at?`, `final_assessment_id uuid?`, `revision int default 0`, `request_id uuid`, `voided_at?`, `replaces_session_id uuid?`; check different participants, enum/type combinations, timestamps monotonic where populated; unique reciter/request; final review must belong to same session via composite reference. |
| `tahfidz_pairing_tokens` | `id uuid PK`, `session_id`, `qr_hash bytea UNIQUE`, `manual_hash bytea`, `expires_at`, `consumed_at?`, `revoked_at?`, `created_at`; unique indexes bound unrevoked, unused tokens per session and per manual hash. |
| `tahfidz_pairing_secret` | `id smallint=1`, `secret bytea`; generated inside the database and used only by the private manual-code hash helper. |
| `tahfidz_session_ayahs` | `session_id`, `surah_no`, `ayah_no`; PK triple, FK session and canonical; selected range contiguous within one juz/surah segment in v1. |
| `tahfidz_rubrics` | `id uuid PK`, `version int UNIQUE`, `tajwid_weight`, `fluency_weight`, `mad_weight`, `passing_score`, dan `min_coverage_pct` bertipe numeric 0–100, `created_at`, `created_by?`. Jumlah bobot harus positif. Versi immutable; config menunjuk satu versi aktif. |
| `tahfidz_assessments` | `id uuid PK`, `session_id`, `version int`, `reviewer_id uuid?`, `comment text?`, `submitted_at`, unique `(session_id,version)` dan `(session_id,id)`. Ujian menyimpan `rubric_id` yang sama dengan sesi, tiga skor integer, `final_score`, `coverage_pct`, dan `exam_passed`. Semua kolom skor bernilai null pada penyimakan. Review bersifat append-only. |
| `tahfidz_assessment_ayahs` | `assessment_id`, `session_id`, `surah_no`, `ayah_no`, `result passed/retry/not_tested`; composite FKs ke asesmen dan ayat pilihan sesi. PK `(assessment_id,surah_no,ayah_no)`. Submit mewajibkan satu hasil per ayat pilihan. |
| `tahfidz_assessment_resolutions` | `assessment_id` PK, `session_id`, `resolved_by uuid?`, `decision accept/dispute`, `reason text?`, `resolved_at`. Satu keputusan append-only per revisi. Alasan wajib untuk dispute. |
| `tahfidz_ayah_progress` | `user_id`, `surah_no`, `ayah_no`, `practice_state not_started/learning/ready`, `first_verified_at?`, `last_verified_at?`, `last_tested_at?`, `needs_revision bool`, `updated_at`; PK user/surah/ayah; projection recomputed from valid completed evidence, not independent truth. |
| `tahfidz_practice_positions` | `user_id`, `target_id`, `surah_no`, `ayah_no`, `updated_at`; PK user/target; validate own active target and canonical ayah. |
| `tahfidz_target_requests` | `user_id`, `operation`, `request_id`, `payload jsonb`, `target_id`, `created_at`; PK user/operation/request. Stores normalized target-command parameters and resulting target ID. Cascades with the owned target. |
| `tahfidz_examiner_assignments` | `id uuid PK`, `examiner_id`, `group_id uuid`, `granted_by?`, `granted_at`, `revoked_by?`, `revoked_at?`. Maksimal satu penugasan aktif per penguji dan grup. Penghapusan akun penguji atau grup melepas penugasan. |
| `tahfidz_exam_admin_requests` | `actor_id`, `operation`, `request_id`, `payload jsonb`, `outcome jsonb`, `created_at`. PK actor/operasi/request untuk audit dan retry assignment, rubrik, serta konfigurasi. |
| `tahfidz_mentor_notes` | `id uuid PK` sekaligus UUID permintaan, `subject_id`, `group_id` saat catatan dibuat, `author_id?`, `body text`, `visible_to_member bool`, `created_at`, `updated_at`. Cakupan grup dan penulis divalidasi server. |
| `tahfidz_audit_logs` | `id uuid PK`, `session_id?`, `actor_id?`, `action`, `reason?`, `old_revision?`, `new_revision`, `created_at`, `change_data jsonb?`. Aksi mencakup void, replacement, penghapusan peserta, dan pengaturan pilot. Alasan privasi disunting otomatis saat akun peserta dihapus. |
| `tahfidz_request_log` | `actor_id`, `operation`, `request_id`, `payload_hash bytea`, `resource_id?`, `error_code?`, `created_at`; PK triple; stores a session reference or rejected manual-claim outcome. |
| `tahfidz_pairing_attempts` | actor id, window start, attempt count; bounded retention; optional hashed network key only if privacy reviewed. |

For audit/log/token/attempt tables, restrict raw selects to necessary server functions. Prefer bounded RPC projections over generic SELECT. Index session reciter/listener/status + time, monitoring snapshot/group+time if query needs, target user/status, assessment session/version, progress user+ayah; use EXPLAIN against synthetic scale. Avoid duplicate indexes on PK. Partial unique pending/paired/in_progress per reciter and optionally listener if UX allows one live session; document and test concurrency. Reviewed sessions may coexist, but cannot start again.

### Lifecycle deletion compatibility

Snapshot kelompok memberi konteks historis tanpa FK restriktif ke `groups`. Scope mutasi tetap membaca keanggotaan yang berlaku. Target, posisi dan proyeksi pribadi penyetor ikut cascade saat profil terhapus. FK peserta sesi memakai `ON DELETE SET NULL`. Sesi belum final dibatalkan setelah salah satu peserta terhapus. Komentar review, alasan dispute dan alasan audit koreksi disamarkan. Histori menampilkan `Akun dihapus` dan metrik distinct peers tidak menghitung akun tersebut.

Jika penyimak terhapus, bukti final numerik tetap berlaku untuk penyetor yang masih aktif. Jika penyetor terhapus, sesi final menjadi voided, rincian review tidak lagi diberikan ke penyimak, dan proyeksi milik penyetor terhapus. Bukti numerik terpisah dari identitas disimpan di tabel tertutup untuk jejak audit. Backend menerapkan pembersihan yang sama pada sesi lama ketika migrasi dijalankan. Keputusan retensi ini sudah diuji pada fixture PostgreSQL.

## 2. Canonical Quran index and target invariants

Validate a trusted ayah-to-juz dataset with declared numbering/version, coverage 114 surahs, 30 juz, no duplicate or missing canonical keys, ordered ordinals, known split boundaries and count per surah. Use same convention as eQuran.id `nomorAyat`; compare reference and existing content including boundary surahs. No API call required to finalize results. Do not invent juz mapping from number of ayat; Quran content and metadata are separate. Seed only verified metadata. Target creation materializes union and ordered milestones atomically. Keep old target archived, recompute new target from user progress; one active target. Practice updates never write verified fields.

## 3. Session lifecycle

```mermaid
stateDiagram-v2
  [*] --> draft
  draft --> waiting_peer: issue token
  waiting_peer --> waiting_peer: rotate token
  waiting_peer --> paired: claim valid token
  paired --> in_progress: both confirm + start
  in_progress --> reviewed: submit review
  reviewed --> completed: reciter accepts
  reviewed --> disputed: reciter requests correction
  disputed --> reviewed: reviewer resubmits
  draft --> cancelled
  waiting_peer --> expired
  waiting_peer --> cancelled
  paired --> cancelled
  in_progress --> cancelled
  disputed --> cancelled: authorized resolution
  completed --> voided: audited operator correction
```

Status values listed above. `expires_at` applies to unclaimed session/pairing window; token expiration is distinct and can be rotated while session still eligible. Suggested TTL QR 5 min, waiting session 30 min (configurable), paired confirmation timeout 15 min; expire via server validation or bounded cleanup, not client clock. Started sessions do not expire due to QR TTL; allow resume after network loss. `ended_at` set by first submitted review; `reviewed_at` latest submission; `completed_at` acceptance time. Durasi = ended_at − started_at. Cancellation before final no verified progress. Final corrections are append-only: operator voids invalid evidence (with reason), recreates a linked replacement if correction approved by both participants; do not silently rewrite original. Keep previous versions for authorized audit. Recompute affected ayah projection after void. User confirmation uses expected revision and assessment id.

## 4. RPC wire contract (proposal, version 1)

All RPC `public.tahfidz_*_v1`, explicit grants to authenticated only; server derives actor from JWT. Prefer typed returns or JSON envelope with documented fields; successful return stable IDs and authoritative state. Mutations accept `p_request_id uuid` except read-only calls; expected revision for state transitions; repeated same actor/operation/id and payload return same durable outcome or current snapshot. Different payload with same key -> conflict. Issue-token retry may rotate token and invalidate old on explicit retry if raw token was lost (never store raw); return current session and `TOKEN_REISSUE_REQUIRED` on duplicate issue request. Client retains idempotency key across timeout and fetches snapshot before retry. Transaction errors roll back request log and mutation together.

| RPC | Input besides request id | Output / rules |
|---|---|---|
| `tahfidz_get_capabilities_v1` | none | contract_version, enabled, can_target, can_pair, can_exam, can_monitor, history_readable; no other user data. |
| `tahfidz_create_target_v1` | `p_juz smallint[]`, `p_target_date date?`, `p_replace bool` | target id, milestones, denominator; validate and lock actor; archive only when explicit. |
| `tahfidz_get_target_v1` | `p_target_id uuid?` | target, milestone progress, counts; own or staff scope through separate monitoring RPC. |
| `tahfidz_archive_target_v1` | `p_target_id` | archived state; block if open session tied to target or define explicit preservation. |
| `tahfidz_save_practice_v1` | target id, surah, ayah, practice state, optional position | validates target membership, own account; does not modify verification. |
| `tahfidz_create_session_v1` | target id, surah, ayah_start/end, activity_type, assessment_mode | session draft + revision + selected ayah; validate eligible reciter; rubric snapshot for exam. |
| `tahfidz_issue_pairing_v1` | session id, expected revision | ephemeral QR payload and manual code, expires_at, new revision; only reciter. |
| `tahfidz_claim_pairing_v1` | QR token OR manual code (exactly one) | session projection and revision; both active, not same actor, group scope, capability/assignment, token hash, locks. Rate limits persisted even rejected attempts (return safe structured result rather than raise after increment). |
| `tahfidz_confirm_pairing_v1` | session id, expected revision | sets caller's confirm timestamp, returns both flags; no role swap. |
| `tahfidz_start_session_v1` | session id, expected revision | in_progress; both confirmed, participants valid; stamp server. |
| `tahfidz_submit_review_v1` | session id, expected revision, outcomes array, scores nullable, comment | listener only; validate exact selected set and no dupes, current authority for exam, calculate counts/score; insert immutable version. |
| `tahfidz_resolve_review_v1` | session id, expected revision, assessment id, decision accept/dispute, reason? | reciter only; dispute retains evidence draft, accept writes final assessment pointer, progress projection and audit atomically. |
| `tahfidz_cancel_session_v1` | session id, expected revision, reason? | participant within allowed state or scoped operator dispute resolution; completed not cancellable. |
| `tahfidz_get_session_v1` | session id | minimal projection according to participant/monitor scope; no token. |
| `tahfidz_list_history_v1` | perspective reciter/listener, cursor, limit, optional date/juz/mode/activity filters | scoped rows and cursor; keyset `(created_at,id)` with deterministic order. |
| `tahfidz_get_dashboard_v1` | none | target unique counts, total sessions, listening contribution, exam score aggregates. |
| `tahfidz_monitor_v1` | `p_group_id?`, `p_subject_id?`, `p_session_id?`, `p_from?`, `p_until?`, `p_view='members'`, `p_after?`, `p_limit=25`, `p_mode?`, `p_activity?` | Daftar dan ringkasan staf. Batas 1–100 dengan cursor UUID. Tanggal sesi inklusif menurut WIB. Filter kelompok mengikuti otorisasi live dan snapshot kelompok penyetor. |
| `tahfidz_save_mentor_note_v1` | `p_subject_id`, `p_body`, `p_visible_to_member`, `p_request_id` | Pembuatan catatan staf idempoten. Anggota membaca catatan yang dibagikan melalui `tahfidz_get_member_notes_v1()`. |
| `tahfidz_set_examiner_v1` | examiner id, group id, enabled | operator or authorized mentor within own group; grants/revokes audited. |
| `tahfidz_set_config_v1` | `p_enabled`, `p_pairing_enabled`, `p_exam_enabled`, `p_pilot_only`, `p_allow_mentor_assignments`, `p_pilot_ids`, `p_expected_updated_at`, `p_request_id` | Super Admin aktif. Versi timestamp dan satu receipt mengatur retry serta audit atomik. `tahfidz_get_admin_settings_v1(p_after?)` menyajikan konfigurasi, grup, rubrik dan halaman audit. |
| `tahfidz_report_v1` | `p_group_id?`, `p_from?`, `p_until?`, `p_mode?`, `p_activity?` | Super Admin aktif. Snapshot sesi dan ringkasan WIB dari definisi monitoring yang sama. Maksimum 1.000 sesi per ekspor. Payload membuang identitas penyimak, komentar, dan data pairing. |
| `tahfidz_analytics_v1` | none | Ringkasan dashboard untuk staf dalam scope live yang sama dengan `tahfidz_monitor_v1`: total anggota, sesi sah, ayat diuji, menunggu keputusan, dan perlu koreksi; rincian per kelompok; serta maksimum 10 sesi terbaru berstatus `reviewed`/`disputed`. Tidak memuat penyimak, komentar, token, atau rentang ayat. |
| `tahfidz_create_rubric_v1` | weights, passing_score, coverage | super_admin active; create immutable new version, activate atomically. |
| `tahfidz_void_session_v1` | session id, expected revision, reason | super_admin or designated correction authority with narrow scope; invalidate evidence and rebuild progress, audit. |

Implement precise `p_` names and types in shared fixture/schema before connecting clients. Additional optional parameters should be additive; no breaking rename or overload ambiguity. Reject comments beyond agreed maximum (e.g. 2,000 chars), trim whitespace, render escaped. Limit list to 100; validate date range and cursor. Keep token outputs out of analytics. No service role in client.

### Capability Sprint 01

`tahfidz_get_capabilities_v1()` menerima sesi `authenticated` dan mengembalikan objek versi 1 dengan enam boolean. Tanpa profil aktif, seluruh boolean bernilai `false`. Pilot memerlukan grup yang terdaftar dan aktif. Anggota tanpa grup dapat memperoleh `can_target` hanya dalam rollout global, sementara `can_pair` tetap memerlukan grup. Murabbi harus menjadi penanggung jawab grup pada relasi live untuk pairing dan monitoring. Super Admin aktif memperoleh capability monitoring ketika fitur aktif, termasuk saat pilot. Capability tersebut tidak memberi otorisasi membaca data monitoring. `can_exam` menandai hak menjadi penguji berdasarkan penugasan aktif. `history_readable` tersedia untuk anggota/Murabbi yang memenuhi scope atau akun aktif yang punya sesi sendiri, termasuk saat flag dimatikan.

### Target dan latihan Sprint 02

| RPC | Parameter dan perilaku |
|---|---|
| `tahfidz_create_target_v1` | `p_juz smallint[]`, `p_request_id uuid`, `p_target_date date = null`, `p_replace boolean = false`. Terima 1–30 elemen, tolak nilai null/di luar 1–30, dan normalisasi duplikat menjadi daftar juz unik terurut. Target aktif memerlukan `p_replace=true` sebelum target pengganti dibuat. Pengarsipan dan materialisasi ayat berada dalam satu transaksi. |
| `tahfidz_get_target_v1` | `p_target_id uuid = null`. Tanpa ID membaca target aktif milik sendiri atau mengembalikan `null`. ID eksplisit membaca target sendiri, termasuk arsip. Target orang lain dan ID tak dikenal sama-sama menghasilkan `NOT_FOUND`. |
| `tahfidz_archive_target_v1` | `p_target_id uuid`, `p_request_id uuid`. Ubah target sendiri menjadi `archived`; permintaan ulang mempertahankan waktu arsip. Milestone, anggota ayat, dan posisi tetap tersedia. Sejak Sprint 03, sesi terbuka yang masih berlaku memblokir archive dan replace dengan `TARGET_HAS_ACTIVE_SESSION`. |
| `tahfidz_save_practice_v1` | `p_target_id uuid`, `p_surah smallint`, `p_ayah smallint`, `p_practice_state text`, `p_request_id uuid`, `p_save_position boolean = true`. Ayat harus menjadi anggota target aktif sendiri. State `not_started`, `learning`, atau `ready` bersifat lintas target untuk ayat yang sama. Posisi bersifat per target dan hanya bergerak jika diminta. |

Keempat RPC mengembalikan snapshot JSON dengan `target_id`, `status`, `started_at`, `archived_at`, `target_date`, `juz`, `milestones`, `progress`, dan `position`. Setiap milestone memuat ID, juz, surah, batas ayat inklusif, urutan, serta jumlah total, latihan, terverifikasi, dan perlu ulang. `progress` memberi total yang sama untuk satu target dan `verified_pct` dengan satu desimal. Posisi kosong bernilai `null`. Hasil agregat dihitung dari keanggotaan target dan proyeksi ayat milik pemilik. Latihan tidak mengubah kolom verifikasi atau catatan diuji.

Hanya anggota aktif dapat membaca target sendiri, termasuk secara read-only saat flag dimatikan atau grup keluar dari pilot. Mutasi memerlukan capability target saat ini. Untuk anggota aktif tanpa grup, mutasi hanya tersedia dalam rollout global. Seluruh mutasi mengambil row lock profil terlebih dahulu, lalu share lock konfigurasi dan baris pilot terkait. Batas satu target aktif juga ditegakkan oleh unique index parsial.

Idempotency memakai ruang nama `(actor, operasi, request_id)`. Payload yang setara mengembalikan snapshot terkini dari target yang dirujuk, tanpa mengulang mutasi atau mengembalikan posisi ke hasil lama. Payload berbeda dengan kunci sama menghasilkan `IDEMPOTENCY_CONFLICT`. Error tambahan Sprint 02 meliputi `TARGET_ALREADY_ACTIVE`, `INVALID_REQUEST_ID` dan `INVALID_PRACTICE`. Pesan kode aplikasi stabil, sementara SQLSTATE `42501` menandai penolakan akses, `22023` masukan invalid dan `P0001` konflik atau resource tak tersedia.

### Pairing Sprint 03

| RPC | Parameter dan hasil |
|---|---|
| `tahfidz_create_session_v1` | `p_target_id uuid`, `p_surah smallint`, `p_ayah_start smallint`, `p_ayah_end smallint`, `p_activity_type text`, `p_assessment_mode text`, `p_request_id uuid`. Rentang wajib kontigu dalam satu milestone target milik penyetor. Hasilnya snapshot `draft` dengan revisi 0. |
| `tahfidz_issue_pairing_v1` | `p_session_id uuid`, `p_expected_revision int`, `p_request_id uuid`. Hanya penyetor yang dapat menerbitkan atau merotasi. Sukses mengembalikan `{ok,qr_payload,manual_code,token_expires_at,session}`. Retry penerbitan dengan kunci sama mengembalikan `{ok:false,error:'TOKEN_REISSUE_REQUIRED',session}`. Rotasi menggunakan revisi terkini dan kunci baru. |
| `tahfidz_claim_pairing_v1` | `p_request_id uuid`, tepat satu dari `p_qr_token text` berisi payload lengkap atau `p_manual_code text`. Sukses mengembalikan `{ok:true,session}`. Kode tidak valid, kedaluwarsa, self-pair, grup berbeda, atau klaim yang kalah mengembalikan `{ok:false,error:'PAIRING_INVALID'}`. Batas percobaan manual mengembalikan `PAIRING_RATE_LIMIT`. |
| `tahfidz_confirm_pairing_v1`, `tahfidz_start_session_v1`, `tahfidz_cancel_session_v1` | `p_session_id uuid`, `p_expected_revision int`, `p_request_id uuid`. Masing-masing menghasilkan snapshot. Konfirmasi hanya menulis timestamp pihak pemanggil sekali. Start memerlukan dua konfirmasi dan scope aktif kedua pihak. Pembatalan oleh peserta aktif tetap tersedia saat flag dimatikan atau scope berubah. |
| `tahfidz_get_session_v1` | `p_session_id uuid`. Snapshot hanya untuk peserta terkait dengan akun aktif. Isinya status, revisi, perspektif, waktu server, daftar ayat, dan nama minimum pihak yang masih memenuhi scope. `target_id` hanya tersedia untuk penyetor. Jika resource tak dikenal atau di luar scope, hasilnya `NOT_FOUND`. |

Mode `listening` tersedia setelah flag pairing aktif. Mode `exam` juga memerlukan flag ujian dan rubrik aktif saat sesi dibuat. Sejak Sprint 05, klaim dan start exam memeriksa penugasan penguji. Status `draft` dan `waiting_peer` berbagi batas 30 menit sejak pembuatan. QR dan kode manual berlaku maksimal lima menit tanpa memperpanjang batas sesi. Klaim membuka jendela konfirmasi 15 menit. `in_progress` tidak bergantung pada TTL pairing.

Klaim mengambil lock profil secara berurutan berdasarkan UUID, lalu mengunci sesi dan token. Rotasi mencabut pasangan kredensial lama; satu klaim mengonsumsi QR dan kode manual sekaligus. Backend hanya menyimpan hash token dan hash berkunci untuk kode manual. Maksimal lima percobaan manual per jendela satu menit per akun aktif. Kegagalan terhitung dikembalikan sebagai hasil agar counter tersimpan. Retry dengan kunci sama tidak mengulang klaim atau menambah counter; receipt kegagalan manual dibersihkan saat jendela baru setelah lebih dari 15 menit. Hash dan token tidak muncul di snapshot atau payload log.

### Review penyimakan Sprint 04

| RPC | Parameter dan perilaku aktual |
|---|---|
| `tahfidz_submit_review_v1` | `p_session_id uuid`, `p_expected_revision int`, `p_outcomes jsonb`, `p_request_id uuid`, `p_comment text = null`, `p_scores jsonb = null`. Penyimak atau penguji terkait mengirim tepat satu hasil `passed`, `retry`, atau `not_tested` untuk setiap ayat pilihan. Input menolak kunci ekstra, ayat di luar sesi, duplikat, dan data hilang. Skor hanya diterima pada ujian. Komentar opsional sampai 2.000 karakter. |
| `tahfidz_resolve_review_v1` | `p_session_id uuid`, `p_expected_revision int`, `p_assessment_id uuid`, `p_decision text`, `p_request_id uuid`, `p_reason text = null`. Hanya penyetor dapat menyetujui atau meminta koreksi atas review terbaru. `dispute` memerlukan alasan hingga 2.000 karakter. `accept` menyelesaikan sesi dan memperbarui proyeksi dalam transaksi yang sama. |
| `tahfidz_get_session_v1` | Snapshot menambah `ended_at`, `reviewed_at`, `completed_at`, `duration_seconds`, `final_assessment_id` dan `review`. Kedua peserta membaca ID sesi dan review yang sama dengan perspektif masing-masing. `review` memuat ID/versi asesmen, komentar, hasil ayat, hitungan server, dan keputusan untuk revisi terbaru. |

Alur status adalah `in_progress → reviewed → completed` atau `reviewed → disputed → reviewed`. Pengajuan pertama menetapkan waktu selesai penyimakan. Revisi berikutnya menyimpan asesmen baru dan memperbarui waktu review, sedangkan durasi tetap dihitung dari waktu mulai hingga pengajuan pertama. Keputusan sebelumnya dan hasil ayatnya tetap tersimpan. Kedua peserta harus aktif dan memenuhi scope pairing untuk mutasi baru. Ketika peserta dihapus, sesi yang belum final dibatalkan dan referensi pelaku pada audit review dilepas.

Retry dengan payload setara mengembalikan snapshot terkini tanpa revisi kedua. Hasil ayat dinormalisasi menurut urutan kanonis sebelum sidik request dihitung. Payload lain dengan kunci sama menghasilkan `IDEMPOTENCY_CONFLICT`. Keputusan atas ID asesmen lama ditolak dengan `STALE_ASSESSMENT` ketika revisi sesi sudah sesuai. Counter dan durasi dihitung di server. Nilai `tested_count` mencakup `passed + retry`.

Accept memproyeksikan kembali ayat yang benar-benar diuji dari bukti sesi selesai milik penyetor. Bukti lulus lama tetap berlaku, sementara `needs_revision` mengikuti hasil diuji terbaru berdasarkan `ended_at` dan ID sesi, termasuk bila dua review diterima dalam urutan berbeda. `not_tested` tidak mengubah proyeksi. State latihan dipertahankan. Void menggunakan fungsi proyeksi yang sama sejak Sprint 06.

### Ujian dan rubrik Sprint 05

| RPC | Parameter dan hak akses |
|---|---|
| `tahfidz_set_examiner_v1` | `p_examiner_id uuid`, `p_group_id uuid`, `p_enabled bool`, `p_request_id uuid`. Super Admin aktif dapat mengatur lintas grup. Murabbi aktif memerlukan delegasi global dan hanya dapat mengatur grup yang saat ini ditanganinya. Murabbi tidak dapat memberi penugasan kepada dirinya sendiri. Penguji dapat berupa anggota aktif di grup tersebut atau Murabbi yang menanganinya. Pencabutan tetap tersedia setelah penguji pindah atau nonaktif. |
| `tahfidz_create_rubric_v1` | `p_tajwid_weight numeric`, `p_fluency_weight numeric`, `p_mad_weight numeric`, `p_passing_score numeric`, `p_min_coverage_pct numeric`, `p_request_id uuid`. Khusus Super Admin aktif. Membuat versi baru dan mengubah pointer rubrik aktif dalam satu transaksi. |
| `tahfidz_set_exam_config_v1` | `p_exam_enabled bool`, `p_allow_mentor_assignments bool`, `p_request_id uuid`. Khusus Super Admin aktif. Kedua nilai default false. Mengaktifkan ujian tidak mengaktifkan flag Tahfidz atau pairing. |

Anggota yang memenuhi scope pairing dapat membuat sesi ujian ketika flag ujian aktif, termasuk `ikhtibar` dengan rentang sampel. `can_exam` tidak diperlukan untuk menjadi penyetor. Penguji memerlukan penugasan aktif di grup sesi saat klaim, start dan submit, dengan status dan penugasan diperiksa ulang setelah lock. Klaim yang gagal tetap memakai `PAIRING_INVALID`. Start/submit menolak penguji yang kehilangan penugasan dengan `EXAMINER_REQUIRED`. Penyetor masih boleh menerima hasil yang sudah sah dikirim sebelum penugasan dicabut, selama scope sesi tetap berlaku.

Rubrik default v1 berbobot **1:1:1**, ambang **75**, dan minimum cakupan **100% ayat pilihan berhasil**. Sesi menyimpan referensi versi saat dibuat. Nilai akhir adalah rata-rata berbobot yang dibulatkan dua desimal. Cakupan adalah `passed / selected × 100`; keputusan cakupan memakai perbandingan tepat sebelum pembulatan tampilan. Review ujian mengembalikan `scores`, `final_score`, `coverage_pct` dan `exam_passed`, sedangkan snapshot sesi mengembalikan `rubric`. Semua field tersebut null pada penyimakan. Field `p_scores` ujian hanya menerima tiga integer 0–100, yaitu `tajwid`, `fluency` (kefasihan), dan `mad`.

### Contoh payload ujian Sprint 05

```json
{
  "p_session_id":"00000000-0000-4000-8000-000000000001",
  "p_request_id":"00000000-0000-4000-8000-000000000002",
  "p_expected_revision":5,
  "p_outcomes":[{"surah_no":112,"ayah_no":1,"result":"passed"},{"surah_no":112,"ayah_no":2,"result":"retry"}],
  "p_scores":{"tajwid":85,"fluency":90,"mad":80},
  "p_comment":"Ulangi ayat kedua."
}
```

Assumes selected ayat 1–2, mode exam. Listening `p_scores:null`. Server derives `passed_count=1`, `retry_count=1`, `tested_count=2`, coverage 50%, final score based on stored rubric (85 with equal weighting); with default coverage 100%, exam not passed. Do not trust a supplied final score or totals.

### Progres, histori, dan koreksi Sprint 06

| RPC | Parameter dan hasil |
|---|---|
| `tahfidz_get_target_progress_v1` | `p_target_id uuid = null`, `p_surah_no smallint = null`, `p_after_ordinal int = null`, `p_limit int = 100`. Target aktif atau arsip milik sendiri. Hasil `{target,ayahs,next_cursor}`. Per ayat memuat ordinal, nomor surah/ayat/juz, latihan, waktu verifikasi pertama/terakhir, waktu diuji terakhir dan `needs_revision`. Target kosong menghasilkan `target:null` dan daftar kosong. |
| `tahfidz_get_dashboard_v1` | Tanpa parameter. Hasil `{active_target,verified_ayahs,activity}`. Masing-masing perspektif `reciter` dan `listener` dalam `activity` memiliki `completed_sessions`, `distinct_peers`, `tested_ayahs`, `exam_sessions`, `passed_exams` dan `average_exam_score`. Target aktif pribadi hanya untuk role anggota. |
| `tahfidz_list_history_v1` | `p_perspective text`, `p_cursor jsonb = null`, `p_limit int = 20`, `p_date_from date = null`, `p_date_to date = null`, `p_juz smallint = null`, `p_mode text = null`, `p_activity text = null`. Batas 1–100 baris. Filter tanggal berlaku pada waktu pembuatan sesi, dengan tanggal awal/akhir inklusif dalam WIB. Urutan stabil `(created_at,id)` menurun. Kirim ulang `next_cursor` apa adanya bersama filter yang sama. |
| `tahfidz_void_session_v1` | `p_session_id uuid`, `p_expected_revision int`, `p_reason text`, `p_request_id uuid`. Super Admin aktif dapat membatalkan bukti sesi completed, termasuk saat flag mati. Voiding, rekalkulasi dan audit atomik. Hasil minimal berupa ID sesi, status, revisi dan waktu void. |
| `tahfidz_create_replacement_v1` | `p_voided_session_id uuid`, `p_target_id uuid`, `p_request_id uuid`. Penyetor yang sama dapat membuat draft terhubung pada target aktif yang mencakup rentang lama. Hanya penyimak asli yang dapat klaim. Start dan accept tetap melalui konfirmasi standar. Satu pengganti yang belum batal/kedaluwarsa diperbolehkan per sesi. Retest ujian memakai rubrik aktif saat sesi baru dibuat. |

Metrik hanya memakai asesmen final dari sesi `completed` tanpa void. Ayat unik terverifikasi dihitung sekali per penyetor, termasuk pada target pengganti. Volume diuji menjumlahkan `passed + retry` per sesi sah, sehingga Muraja'ah berulang menambah volume. Void menghapus kontribusi sesi itu saja. Bila masih ada bukti valid untuk ayat yang sama, waktu verifikasi dan status dihitung ulang dari bukti yang tersisa. Bila tidak ada, waktu diuji/verifikasi kembali null dan `needs_revision` kembali false, dengan latihan tetap tersedia.

Contoh JSON untuk satu halaman. Timestamp cursor dipertahankan sebagai string agar presisi mikrodetik tidak hilang ketika dikirim ulang. Fixture lengkap dipakai oleh Vue, Flutter, dan replay SQL.

```json
{
  "perspective": "reciter",
  "items": [{
    "session_id": "00000000-0000-4000-8000-000000000002",
    "created_at": "2026-12-01T17:00:00.123456+00:00",
    "status": "completed",
    "is_valid_evidence": true,
    "tested_ayahs": 2
  }],
  "next_cursor": {
    "created_at": "2026-12-01T17:00:00.123456+00:00",
    "session_id": "00000000-0000-4000-8000-000000000002"
  }
}
```

## 5. Security, grants and RLS

| Resource | Member | Listener/examiner | Murabbi | Super Admin |
|---|---|---|---|---|
| Quran metadata | Read when allowed | Read | Read | Read; seed via migration |
| Target/progress | Own read, RPC practice/target | No partner full target | Scoped read of current members | Global read |
| Session/review | Own reciter read/confirm | Own listener read/review | Scoped monitoring projection | Global scoped admin functions |
| Tokens/attempts/request log | No raw access; issue/claim RPC | Same | No raw access | No raw access by default |
| Rubrics | Read effective version | Read | Read | RPC create version |
| Assignment | Own capabilities | Own capabilities | Own group management if authorized | Global management |
| Notes | Own visible | No | Own scope | Global appropriate |
| Audit | Own status history minimal | Own minimal | Scoped correction audit | Global allowlisted audit |

Enable RLS on every new table in same migration as creation; explicit revoke from anon/public and authenticated writes, grant only narrowly needed reads. All client mutating operations RPC, no direct inserts/upserts that bypass invariants. If monitoring is RPC-only, do not grant raw table reads; policies still deny unrelated access. `SECURITY DEFINER` only when needed to read protected scope/perform controlled mutations; qualify `public.*`, `auth.uid()`, lock `search_path`, restrict EXECUTE, avoid dynamic SQL, explicitly verify active actor, participant, group, assignment, state, feature flag on every request. No unrestricted profile SELECT or role changes. Return only name and minimum identity after valid pairing. For read projections, ensure no join leaks phone/email/NIM/QR. Super Admin is app role, not DB owner. Anon/pending/nonaktif denied, including stale JWT. Flag off disables new writes even with direct RPC; existing history remains scoped read. Decide orderly completion of already in-progress sessions before kill switch; emergency off rejects all mutations except authorized cancel/void and configuration.

### Atomicity and concurrency

Use row locks in documented order (actor/profile/group scope where needed, session, token, target/progress in canonical key order) and uniqueness; lock both participants in stable UUID order when claim to avoid deadlocks. Recheck status/group under transaction after locks; use retry on serialization/deadlock with same idempotency key. Claim consumes both QR and manual code atomically; concurrent second claimant loses. Random QR >=128 bits, opaque, hash using reviewed crypto primitive; manual 8 chars generated securely, use keyed hash/secret where supported and rate limit (e.g. 5 attempts per minute/account, additional global safeguards); invalid/expired code generic error. Verify supported Postgres crypto extension in staging. QR payload `halaqah:tahfidz:v1:<token>`. Do not reuse `profiles.qr_token`. Never return token hash.

On final acceptance: lock session, validate final review and actor, write completed state, recompute affected rows from authoritative `completed` non-voided assessments, audit, commit. `first_verified_at` min completed timestamp of valid pass, `last_verified_at` max; latest tested result ordered by ended_at + id excluding not_tested; no passed evidence clears verification. Preserve practice state. Reports derive aggregate from same logic. Volume = sum tested counts (passed+retry); contribution = count completed listener sessions and distinct nonnull reciter IDs, no counting cancelled/disputed/voided. Use consistent server aggregation across web/mobile.

## 6. Error and client compatibility

Stable application codes: `FEATURE_DISABLED`, `AUTH_REQUIRED`, `ACCOUNT_INACTIVE`, `FORBIDDEN`, `INVALID_TARGET`, `INVALID_AYAH_RANGE`, `PAIRING_INVALID`, `PAIRING_RATE_LIMIT`, `PAIRING_CONFLICT`, `INVALID_STATE`, `STALE_REVISION`, `INVALID_ASSESSMENT`, `IDEMPOTENCY_CONFLICT`, `TOKEN_REISSUE_REQUIRED`, `NOT_FOUND`, `CONTRACT_UNAVAILABLE`. Use consistent structured JSON or mapped SQLSTATE with stable safe message; never expose raw SQL stack. Unauthorized lookups indistinguishable from missing where appropriate. Rate-limit returns structured outcome without rollback. Clients parse explicit nullable fields, dates `YYYY-MM-DD`, timestamps ISO UTC; display WIB consistently. On unknown enum/version fail safe and show refresh/update message, never treat as completed. Realtime optional, subscribe only scoped session and refetch; fallback polling with cleanup; no broad profile channels. If publication not proven safe, use scoped RPC polling instead.

## 7. Migration order and verification

Baseline existing berakhir pada `20261201100000_fix_sync_murabbi_search_path.sql`. Migrasi Tahfidz berjalan berurutan dari foundation `20261202090000`, target `20261202100000`, pairing `20261202110000`, review `20261202120000`, ujian `20261202130000`, progres/histori `20261202140000`, monitoring `20261202150000`, pengaturan/laporan `20261202160000`, hingga analitik `20261202170000`. Sprint 12 menambahkan `20261202180000_harden_baseline_definer_search_path.sql` yang mengunci `search_path` pada `get_current_user_role` dan `handle_new_user` serta mencabut EXECUTE trigger signup dari role klien. Total **33 migrasi** (23 baseline + 10 aditif: 9 Tahfidz + 1 hardening baseline) lulus replay lokal dan telah diterapkan seluruhnya ke staging; dry run staging melaporkan **nol migrasi tertunda**. Flag staging berada pada posisi off (`enabled=false`, `pairing=false`, `exam=false`, `pilot_only=true`, 0 grup pilot); aktivasi pilot menunggu persetujuan release owner. [Handoff Sprint 09-11](SPRINT-09-11-STAGING.md) · [Bukti Sprint 12](SPRINT-12-VERIFICATION.md) · [Release candidate Sprint 13](SPRINT-13-RELEASE-CANDIDATE.md)
