# INTEGRATION MAP | Existing application + Tahfidz

Use actual HEAD and Graphify before edit; file names proposed may adapt to repo conventions. The boundary below is not a rigid whitelist: necessary fixes should be narrowly scoped and explained, with regression coverage. Sources are visible at [baseline repository](https://github.com/awaaaaja/halaqah/tree/e6cf1c728e5fbb866642a683a6ccd4c9515664d9).

## 1. Web Vue

| Existing file | Integration | Avoid / regression |
|---|---|---|
| `src/router/index.js` | Import/register lazy Tahfidz routes; `meta.requiresAuth`, role existing. Keep pending/nonaktif redirect. Route definitions can be separate file if helpful. | No rewrite guard/redirect map; test cross-role direct URL. |
| `src/components/layout/BottomNav.vue` | Add role-aware entry or accessible submenu; feature flag and active-route detection. | Existing five member/admin items, sidebar/super admin still accessible; test mobile overflow. |
| `src/components/layout/AppLayout.vue` | Only if needed for existing layout slot/menu. | Preserve shell behavior. |
| `src/lib/supabase.js`, `src/stores/authStore.js`, `src/composables/useAuth.js` | Read existing client/session; no new auth. | No token/role policy changes. |
| `src/composables/useQrScanner.js` | Reuse callback, stop camera on unmount/success and pause; new Tahfidz payload parser in feature. | Do not modify attendance semantics or global cooldown for Tahfidz. |
| `src/components/qr/QRCard.vue`, `QRFrame.vue` | Reuse style only if useful. | Personal attendance token remains persistent. |
| `src/composables/useQuran.js`, `src/stores/quranStore.js` | Reuse fetch content; new adapter if needed; test loading/error state isolation. | No overwrite bookmark or store globally with unrelated context. |
| `src/views/user/quran/BacaSuratView.vue` | Link Tahfidz via explicit context or separate memorization view; extract minimal reusable reader pieces only if tested. | Preserve playback, scroll, bookmark, tafsir and original route. |
| `src/views/admin/BerandaView.vue`, `src/views/super-admin/DashboardView.vue` | Optional link/cards to new monitoring screen. | No recomputing existing metrics or global UI redesign. |
| `public/sw.js`, `public/manifest.json`, `src/main.js`, `vercel.json` | Inspect cache/version/deep-link behavior; touch only for verified need. | No caching private RPC response; old tabs and SPA refresh. |

Proposed new structure:

```text
src/
  views/user/tahfidz/          # dashboard, target, milestone, memorization, session, review, history
  views/admin/tahfidz/         # monitoring, detail, assignment, exam entry
  views/super-admin/tahfidz/   # global, config, audit
  components/tahfidz/          # forms, scanner wrapper, progress, session card
  composables/useTahfidz.js
  composables/useTahfidzPairing.js
  stores/tahfidzStore.js       # feature state, cleared at logout
  lib/tahfidz/                 # RPC adapter, DTO parsing, QR parser, pure helpers
  router/tahfidzRoutes.js      # optional
```

Suggested URLs: `/tahfidz`, `/tahfidz/target`, `/tahfidz/target/:id`, `/tahfidz/menghafal/:id`, `/tahfidz/setor`, `/tahfidz/simak`, `/tahfidz/sesi/:id`, `/tahfidz/riwayat`; member role. `/monitoring-tahfidz` and `/:userId` under it for admin/super_admin with scoped RPC; `/monitoring-tahfidz/sesi/:id` for staff details/review if participant; `/dashboard/tahfidz` and `/dashboard/tahfidz/pengaturan` for operator. Avoid conflicting dynamic/static path order. Route-level flag should handle unavailable old backend gracefully; backend authorization independent of route.

## 2. Flutter

| Existing file | Integration | Avoid / regression |
|---|---|---|
| `mobile/lib/app/app.dart` | Add role-aware Tahfidz destinations and route registration consistent with `_activeDestination`, shell and nested navigator. | No broad route allowance; test deep link, back, logout, pending, nonaktif. |
| `mobile/lib/main.dart` | Inject new `TahfidzRepository` provider using existing Supabase singleton; nullable availability or capability probe. | Do not recreate client or replace existing providers. |
| `mobile/lib/core/config/app_config.dart` | Optional build flag only if needed, default false and compatible with constructor tests; runtime backend feature flag is authority. | Do not modify flavor, URL/key validation or auth callback. |
| `mobile/lib/core/auth/session.dart`, `supabase_auth_repository.dart` | Consume verified `Profile`, role and account phase. | No new role, no caching outdated permission; refresh state on resume. |
| `mobile/lib/features/study/quran_page.dart` | Reuse injectable `QuranContent`, cached API data, audio pattern; create independent Tahfidz reader. | `_SurahPage` private; don't expose by sweeping refactor; don't break bookmark/tafsir. |
| `mobile/lib/features/attendance/member_qr_page.dart`, `meeting_page.dart` | Reuse plugin conventions, permission and lifecycle patterns. | Do not route Tahfidz through attendance repository/controller. |
| `mobile/pubspec.yaml` | Existing QR, audio, export, UUID and Supabase adequate. | No dependency upgrade unrelated to feature. |
| `mobile/lib/app/theme.dart` | Consume existing theme. | Avoid global palette, typography or app bar redesign. |

```text
mobile/lib/features/tahfidz/
  tahfidz.dart                  # provider and exports
  tahfidz_models.dart
  tahfidz_repository.dart
  supabase_tahfidz_repository.dart
  tahfidz_controller.dart
  dashboard_page.dart
  target_page.dart
  memorization_page.dart
  pairing_page.dart
  session_page.dart
  review_page.dart
  history_page.dart
  monitoring_page.dart
  widgets/
mobile/test/tahfidz_*_test.dart
mobile/tool/tahfidz_fixture.json
mobile/tool/replay_tahfidz.mjs
```

Suggested top-level sections `/anggota/tahfidz`, `/mentor/tahfidz`, `/pengelola/tahfidz` consistent with Role.home; use internal navigator or explicit nested routes for session detail and back navigation. Update `_activeDestination` carefully because current allowlist compares full section paths. Ensure session scope is revalidated before constructing feature or fetching data; dispose providers/subscriptions on role/logout. Use repository interface and fixture override for widget tests.

## 3. Supabase boundary

New timestamped migrations only; `tahfidz_*` namespace. Existing `profiles`, `groups`, Auth read for actor and scope; no direct client update of profile to enable peer search. `tahfidz_*_v1` RPC shared across clients. Keep attendance `sessions`, `attendances`, profile QR token, ASA `penilaian_asa`, `penilaian_user_view`, `asa_settings`, worship logs, notes and bookmarks unchanged. Group lifecycle and deletion tested for new references; if a cleanup hook is necessary, isolate it and add migration plus tests, not destructive changes to previous SQL. Do not update production schema from agent default.

## 4. Cross-platform vertical slice

```mermaid
sequenceDiagram
  participant W as Vue reciter
  participant DB as Tahfidz RPC / Postgres
  participant M as Flutter listener
  W->>DB: create session, issue token
  DB-->>W: QR + revision
  M->>DB: claim token
  DB-->>M: session projection
  W->>DB: fetch/confirm
  M->>DB: confirm/start
  M->>DB: submit review
  W->>DB: fetch review, accept
  DB->>DB: atomic completion + progress
  DB-->>W: final snapshot
  M->>DB: fetch history
  DB-->>M: same session ID
```

Run inverse Flutter reciter/Web listener as well. Shared test fixture contains canonical keys, status, timestamps, outcomes, nullable scores, expected aggregates and error codes. Do not duplicate scoring or authorization in UI. Local state is draft or cache only; after every write refetch snapshot and verify revision. Keep both client releases compatible with backend contract and feature flag.

## 5. Dependency review with Graphify

Before changes query web/mobile route→auth→profile→RPC, attendance scanner→attendance writes, Quran loader→audio/bookmark, existing group/account delete paths, report consumers. After changes query Tahfidz paths; verify no unexpected new edges from Tahfidz to attendance/ASA/amalan mutations. Look for existing files changed unexpectedly; use `git diff --stat`, `git diff --name-only`, source trace and graph as complementary checks. Refresh graph locally following SYSTEM-AUDIT sanitization. Record dependency deltas per sprint; don't commit graph output. If source differs from snapshot, use source and update this map.
